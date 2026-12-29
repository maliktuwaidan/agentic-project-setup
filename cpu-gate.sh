#!/bin/sh
# agent-cpu-gate: nothing new starts while the server uses over 60% of its total CPU (decision 49). Memory low (over 70% in
# use and under 1536 MB available, decision 54): a heavy run waits, a new agent or workflow is refused at once.
#   agent-cpu-gate hook      Claude Code hook. PreToolUse: every new subagent, workflow and shell command waits in the queue,
#       then starts (no output); still over a limit after AGENT_CPU_WAIT: not started, the model is told to send the
#       call again, never to drop the task (decision 51). At once passes a command that in every part only
#       looks or stops (agent-cpu-gate status, ps, free, top -b, kill, ...) or only reads cheaply: cat, head, tail, sed -n 5,9p,
#       wc, stat, ss, df, which, diff, printf, grep and ls without recursion, sort, uniq and tr in a pipe, jq without a glob,
#       git status, log, diff, show, grep, ls-files, the lists of branch, remote and worktree, gh <noun> view, list, checks,
#       all with plain options, also after rtk bypass; a common script NAME=word alone; a plain $NAME as an argument, never
#       in an option (but head -$N, tail -n$N). A redirect to a file, $(...), a comment, /dev/, a loop, any other command or
#       a doubt queues. Before a wait the kit's guards beside this script see the call: one refuses it = no wait.
#       A wait is logged (cpu-holds.log). UserPromptSubmit: the first message of a conversation is never held; over a
#       limit one line of context says the server is busy
#   agent-cpu-gate status    one line: use, limits, how many wait; exit 0 (with --exit-code: 1 while over a limit)
#   agent-cpu-gate run -- <cmd> [args...]
#       heavy runs (full tests, preflight, release), one at a time on the machine: flock on AGENT_HEAVY_LOCK
#       (/tmp/agent-heavy-run.lock), then the queue; waits up to AGENT_HEAVY_WAIT s (3600), then exit 75; otherwise the
#       command's own exit code
# The queue: one machine-wide flock (AGENT_GATE_LOCK, /tmp/agent-gate.lock) for every user and session. Only its holder
# measures, and leaves when the server is free, so starts go one by one, about in order. A heavy run waits for
# memory outside this lock. The kernel frees the lock of a process that dies. What already runs is never touched.
# CPU = busy share of all cores (/proc/stat, not the load average). Memory = MemTotal - MemAvailable (/proc/meminfo).
# Memory holds only what adds much of it (an agent, a workflow, a heavy run), never a plain shell command: the sessions
# that wait hold the memory, so their commands must go on to finish and free it.
# Env (settings.json "env", kept on updates): AGENT_CPU_MAX=60 and AGENT_MEM_MAX=70 (percent; 100 turns one off),
# AGENT_MEM_FREE_MIN=1536 (MB available; memory counts as low only under it; 999999 = the percent alone decides),
# AGENT_CPU_WAIT=600 (seconds in the queue; at most 3500, the hook timeout is 3600).
# Fails open: a value that cannot be read never holds anything back.
set -u
WINDOW=2
STAT="${AGENT_CPU_STAT:-/proc/stat}"; MEMINFO="${AGENT_MEMINFO:-/proc/meminfo}"   # other files only in tests
LOCK="${AGENT_GATE_LOCK:-/tmp/agent-gate.lock}"
LAST="${XDG_STATE_HOME:-${HOME:-/nonexistent}/.local/state}/agent-stack/cpu-last"   # "<epoch> <busy> <total> <percent>"
HOLDS="${LAST%/*}/cpu-holds.log"   # "<epoch> <seconds> <tool> <program> started|held", one line per wait of more than 1 s
in=; since=   # the hook's event; when this call began to wait

num() { case "$1" in ''|*[!0-9]*|0?*) echo "$2" ;; *) echo "$1" ;; esac; }
MAX="$(num "${AGENT_CPU_MAX:-}" 60)"; MMAX="$(num "${AGENT_MEM_MAX:-}" 70)"; FREE="$(num "${AGENT_MEM_FREE_MIN:-}" 1536)"; NOMEM=
WAIT="$(num "${AGENT_CPU_WAIT:-}" 600)"; [ "$WAIT" -le 3500 ] || WAIT=3500
now() { date +%s; }

# "<busy> <total>" ticks: user nice system idle iowait irq softirq steal (guest time is already inside user).
# printf %.0f: print would round counters over 2^31 on some awks.
ticks() { awk '$1 == "cpu" { for (i = 2; i <= 9; i++) t += $i; printf "%.0f %.0f\n", t - $5 - $6, t; f = 1; exit } END { exit !f }' "$STAT" 2>/dev/null; }
share() { awk -v b0="$1" -v t0="$2" -v b1="$3" -v t1="$4" 'BEGIN {   # busy percent between two samples, rounded up
    d = t1 - t0; if (d <= 0) exit 1
    p = 100 * (b1 - b0) / d; if (p < 0) p = 0
    r = int(p); if (p > r) r++
    print r }'; }
mem_pct() { awk '$1 == "MemTotal:" { t = $2 } $1 == "MemAvailable:" { a = $2; f = 1 }
    END { if (!f || t <= 0) exit 1; p = 100 * (t - a) / t; r = int(p); if (p > r) r++; print r }' "$MEMINFO" 2>/dev/null; }

cpu_pct() { # cpu_pct [quick]   quick: no 2 s sample when this user's last one is at most 15 s old
  b="$(ticks)" || return 1
  if [ "${1:-}" = quick ] && read -r at b0 t0 p0 2>/dev/null <"$LAST"; then
    age=$(($(now) - $(num "$at" 0)))
    if [ "$age" -ge 0 ] && [ "$age" -lt "$WINDOW" ]; then num "$p0" 0; return 0; fi
    # shellcheck disable=SC2086
    if [ "$age" -ge 0 ] && [ "$age" -le 15 ] && p="$(share "$(num "$b0" 0)" "$(num "$t0" 0)" $b)"; then keep "$b" "$p"; return 0; fi
  fi
  a="$b"; sleep "$WINDOW" 9<&-
  b="$(ticks)" || return 1
  # shellcheck disable=SC2086
  p="$(share $a $b)" || return 1
  keep "$b" "$p"
}
keep() { { mkdir -p "${LAST%/*}" && echo "$(now) $1 $2" >"$LAST.$$" && mv -f "$LAST.$$" "$LAST"; } 2>/dev/null; echo "$2"; }

over() { # over [quick]   true while a limit is passed; sets C, M and F ("?" = cannot be read)
  C='?'
  [ "$MAX" -ge 100 ] || C="$(cpu_pct "${1:-}")" || C='?'
  mem_look   # after the 2 s CPU sample: a value read before it is old when it decides
  cpu_over || mem_low
}
cpu_over() { [ "$C" != '?' ] && [ "$C" -gt "$MAX" ]; }
mem_look() { M="$(mem_pct)" || M='?'; F="$(mem_free)" || F='?'; }
mem_free() { awk '$1 == "MemAvailable:" { printf "%d\n", $2 / 1024; f = 1 } END { exit !f }' "$MEMINFO" 2>/dev/null; }   # MB
mem_low() { # low: over the percent and under the floor of available MB; NOMEM=1 (a shell command): never
  [ -z "$NOMEM" ] && [ "$MMAX" -lt 100 ] && [ "$M" != '?' ] && [ "$M" -gt "$MMAX" ] && { [ "$F" = '?' ] || [ "$F" -lt "$FREE" ]; }
}
mem_top() { # " Top memory by name: name N MB in K, ..." when memory is the cause; else nothing
  # summed by process name: eight left-over servers of 70 MB each outweigh one big process, and a top-3 by process hid them
  mem_low || return 0
  t="$(ps -eo rss=,comm= 2>/dev/null | awk '{ s[$2] += $1; n[$2]++ } END { for (c in s) printf "%d %s %d\n", s[c], c, n[c] }' \
    | sort -rn | head -n 3 | awk '{ printf "%s %d MB in %d, ", $2, $1 / 1024, $3 }' | tr -cd 'A-Za-z0-9._ ,-')"
  [ -z "$t" ] || printf ' Top memory by name: %s.' "${t%, }"
}

lockfile() { { [ -e "$1" ] || { : >>"$1"; chmod 0666 "$1"; }; } 2>/dev/null; }   # world-writable: every user's session shares it

waits() { # called when the call must wait; the first time in a hook: the kit's guards see the event, and a refusal ends the gate
  # Hooks run in parallel and the model hears a refusal only when the slowest one ends. Never agent-call-cap: it counts calls.
  [ -z "$since" ] && [ -n "$in" ] || return 0
  since=$(now); d="$(dirname "$0")"
  for g in agent-wait-guard agent-secret-guard agent-context-nudge; do   # one that fails or hangs changes nothing
    [ -x "$d/$g" ] && o="$(printf '%s' "$in" | timeout -k 1 5 "$d/$g" 2>/dev/null 9<&-)" || continue
    case "$o" in *'"permissionDecision"'*'"deny"'*) exit 0 ;; esac   # that guard's own hook gives the refusal
  done
}
hold() { # hold <tool> <program> started|held   logs the wait since the queue was taken or the first look was over a limit
  [ -n "$since" ] && s=$(($(now) - since)) && [ "$s" -gt 1 ] || return 0
  ( umask 077; mkdir -p "${HOLDS%/*}" && echo "$(now) $s $1 $2 $3" >>"$HOLDS" && [ "$(wc -c <"$HOLDS")" -gt 200000 ] \
    && tail -n +"$(($(wc -l <"$HOLDS") / 2 + 1))" "$HOLDS" >"$HOLDS.$$" && mv -f "$HOLDS.$$" "$HOLDS" ) 2>/dev/null || :
}

admit() { # admit <seconds> [quick]   0 = may start; 1 = still over a limit after the wait; 2 = memory alone is low; sets C, M, F
  end=$(($(now) + $1)); C='?'; M='?'
  [ "$MAX" -lt 100 ] || [ "$MMAX" -lt 100 ] || return 0
  lockfile "$LOCK"
  [ -r "$LOCK" ] && command -v flock >/dev/null 2>&1 || { over "${2:-}" || return 0; cpu_over || return 2; return 1; }   # no queue possible: one look
  exec 9<"$LOCK"   # read-only: an O_CREAT open of another user's file in /tmp fails (fs.protected_regular)
  how="${2:-}"; r=0
  if ! flock -n 9; then
    waits; from=$(now)
    flock -w "$1" 9 || { r=1; ! over quick || cpu_over || r=2; exec 9<&-; return "$r"; }
    [ $(($(now) - from)) -le 5 ] || how=   # a real wait: a fresh sample, so a full queue does not start all at once
  fi
  while over "$how"; do
    cpu_over || { r=2; break; }   # memory alone: a wait in the queue frees none
    how=; waits
    [ "$(now)" -lt "$end" ] || { r=1; break; }
  done
  exec 9<&-
  return "$r"
}

waiting() { # processes in the queue, its head included
  i="$(stat -c %i "$LOCK" 2>/dev/null)" && awk -v i=":$i\$" '/FLOCK/ { for (k = 1; k <= NF; k++) if ($k ~ i) n++ } END { print n + 0 }' /proc/locks 2>/dev/null || echo 0
}

case "${1:-}" in
  hook)
    in="$(cat 2>/dev/null)"
    # 4th line "1": only look, stop and cheap read commands (try: a jq with no regex says no).
    # view: the words the shell would see: no redirects to /dev/null, no quotes (a special character in them is !), a new line
    # as ";", a plain $NAME or ${NAME} as ^ (in no command word, so it passes only as an argument). What is left of a comment,
    # an open quote, a quoted new line, $, a redirect or {a,b} queues. \u0027 is a single quote. (?<!x)x*: no quadratic rescan.
    # An assigned value is one plain word: no option, blank or glob (F=-r; grep $F). 5th line: the program name for the hold log, or "-"
    # A word that is or may become an option through a variable is unknown (grep -$A, ${D}r, an empty $X before -r): queues.
    # name: allow list, a later command must not change with it (PATH, IFS, LD_*, GIT_*, PAGER; zsh ties path to PATH). env: read only
    f="$(printf '%s' "$in" | jq -r '
      def name: "(?:[A-Z]{1,2}[0-9]?|(?![a-z]*path)[a-z][a-z0-9]*|OUT|DIR|LOG|FILE|REPO|ROOT|BASE|SRC|REL|BIN|APP|PID|TMP|URL|SHA|TAG|RUN|VER)";
      def env: "(?:HOME|PWD|OLDPWD|PATH|USER|TMPDIR|(?:CLAUDE|XDG)_\\w+)";
      def var: "\\$(?:(?:" + name + "|" + env + ")(?!\\w)|\\{(?:" + name + "|" + env + ")\\})";
      # over 500 quotes, $, \ and ; together: queues, each costs a regex
      def view: (if ([explode[] | select(. == 34 or . == 36 or . == 39 or . == 59 or . == 92)] | length) > 500 then "#" else . end)
        | gsub("[0-9&]?>>? *(?:/dev/null|&1)(?=[\\s;&|]|$)"; " ")
        | gsub("\\\\(?<e>[^\\n])|\u0027(?<s>[^\u0027\\n]*)\u0027|\"(?<d>(?:[^\"$`\\\\\\n]|\\\\[^\\n]|" + var + ")*)\"|(?<v>" + var + ")";
            (.v // "") + (.e // "") + (.s // "" | split("$") | join("!")) + (.d // "")
            | gsub("(?<v>" + var + ")|[^\\w/.,:=+@%-]"; if (.v // "") != "" then "^" else "!" end))
        | gsub("(?<![;\\s])[;\\s]*\\n\\s*"; "; ") | gsub("[ \\t]+"; " ") | gsub("^ | $"; "");
      # allow list, options too: git grep -O runs a program, uniq a b and ss -D write, printf %n sets a name, %99999999d has no
      # end; git grep: 3 words before -- (each may be a revision, one more scan)
      def args: "( [^ -][^ ]*)*$";
      def cheap: sub("^rtk (bypass )?(?!test )"; "") | (test("&|/dev(/|\\s|$)") | not)
        and ((test(" (-[^ ]*\\^|\\^+-)") | not) or test("^(echo |(head|tail) -[nc]?\\^( [^ -][^ ]*)*$)")) and (
        test("^(agent-cpu-gate status|ps|free|uptime|nproc|pgrep|kill|pkill|top -b[a-z0-9]*|cat|head|tail|cut|wc|date|stat|cd|true|echo|test|\\[|jq(?!.*[*?]))( |$)")   # jq reads about 90 MB per CPU second: no file glob
        or test("^" + name + "=(?!-)[\\w/.,:=+@%~-]*$")
        or test("^gh (pr|issue|run|release|repo|workflow|label|cache|variable|secret|gist|project|ruleset) (view|list|checks)(?!.* (-[a-zA-Z0-9]*w|--w(eb|atch)))( |$)")
        or test("^sed -n [0-9]+(,([0-9]+|!))?p" + args)
        or test("^grep(?!.* (-[a-zA-Z0-9]*[rRd]|--[rd]))( |$)") or test("^ls(?!.* (-[a-zA-Z0-9]*R|--rec))( |$)")
        or test("^sort( -[bdfghkMnrsuVzt0-9,.:_!]+| [0-9,.]+)*$")
        or test("^(tr( -[cCdst]+)*|uniq( -[cdiu]+)*$|which( -a)?|command -v|df( -[hiPT]+)*|ss( -[46aHlnpstux]+)*"
          + "|diff( -([bBiNqsuwy]+|U ?[0-9]+))*)" + args)
        or test("^printf (?!-)([^ %^]|%[0-9.-]{0,4}[bcdfqsuxX%])+( |$)")
        or test("^git( -C [^ ]+| --no-pager)* ((status|rev-parse)( |$)"
          + "|(diff|show|log(?!.* (--(stat|short|num|name|cached|staged|check)|-U)))"
          + "( (--(stat|shortstat|numstat|name-only|name-status|cached|staged|check)|-U[0-9]+"
          + "|-n|-n?[0-9]+|--(oneline|no-merges|decorate|no-color)?|--(format|pretty|date)=[^ ]*|[^ -][^ ]*))*$"
          + "|branch( -a| -r| -vv?| --(all|remotes|show-current)| --(list|merged|no-merged|contains)( [^ -][^ ]*)*)*$"
          + "|remote( -v)?$|worktree list( --porcelain| -v)*$"
          + "|(grep( -[chHiIlLnoqvwEFP]+| -[ABCm] ?[0-9]+| -e [^ -][^ ]*)*( [^ -][^ ]*){0,3}( --|$)|ls-files( -[cdmstz]+)*( --)?"
          + "|merge-base( --(is-ancestor|all))*|check-ignore( -[qv]+)*)" + args + ")"));
      (.tool_input.command // "" | if type == "string" then gsub("^\\s+|(?<!\\s)\\s+$"; "") else "" end) as $c
      | (try (($c | length) > 0 and ($c | length) <= 4000
              and ($c | view | (test("[`$()<>{\\\\\"\u0027#]") | not) and ([splits(" *(\\|\\||&&|;|\\|) *")] | unique - [""]
                | length <= 60 and all(cheap)))) catch false) as $p   # 60 different parts: each costs up to 12 regexes
      | [.hook_event_name // "", .tool_name // "", .transcript_path // "", (if $p then "1" else "" end),
         (first($c | capture("^(rtk\\s+)?([\\w./~-]*/)?(?<w>[a-z][a-z0-9_.-]{0,30})(\\s|$)").w) // "-")] | join("\n")' 2>/dev/null)" || exit 0
    event="$(printf '%s\n' "$f" | sed -n 1p)"; tool="$(printf '%s\n' "$f" | sed -n 2p)"; log="$(printf '%s\n' "$f" | sed -n 3p)"
    if [ "$event" = UserPromptSubmit ]; then   # only a conversation with no answer yet; no path: cannot tell, say nothing
      [ -n "$log" ] || exit 0
      ! grep -qm1 '"type" *: *"assistant"' "$log" 2>/dev/null || exit 0
      over quick || exit 0
      printf '{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"CPU gate: the server is over a limit: CPU %s%% (limit %s%%), memory %s%% (limit %s%%), %s MB available. First tell the owner in one line that the server is busy and the work waits. New commands and agents wait in the start queue by themselves: let them wait and send a held call again; on low memory a new agent is refused at once: do a small task yourself. Do not drop the task."}}\n' "$C" "$MAX" "$M" "$MMAX" "$F"
      exit 0
    fi
    [ "$tool" != Bash ] || [ "$(printf '%s\n' "$f" | sed -n 4p)" != 1 ] || exit 0   # look, stop, read: never held
    # agents sent together: a fresh sample each, so one start counts for the next; a shell command: CPU only (decision 54)
    quick=quick; case "$tool" in Agent|Workflow) quick= ;; *) NOMEM=1 ;; esac
    word="$(printf '%s\n' "$f" | sed -n 5p)"
    admit "$WAIT" "$quick"; r=$?
    [ "$r" != 0 ] || { hold "$tool" "$word" started; exit 0; }
    hold "$tool" "$word" held
    if [ "$r" = 2 ]; then
      why='not started, memory is low and waiting here frees none.'
      way='A small task: do it here; else end idle sessions or send the call again later. This is not an error: do not drop the task and do not report it as failed.'
    else
      why="waited $WAIT s in the queue, the server is still over a limit."
      way='This is a wait, not an error: do not drop the task and do not report it as failed. Send the same call again, it goes back in the queue; repeat until it starts. A background run or agent of yours still works: you may end the turn instead, its notice wakes you.'
    fi
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"CPU gate: %s CPU %s%% (limit %s%%), memory %s%% (limit %s%%), %s MB available (floor %s MB).%s %s To look: agent-cpu-gate status, ps, free (never held). Stop only what you started (TaskStop, kill)."}}\n' "$why" "$C" "$MAX" "$M" "$MMAX" "$F" "$FREE" "$(mem_top)" "$way" ;;
  status)
    r=0; over || r=1   # r=0: over a limit
    [ "$MAX" -lt 100 ] && c="limit $MAX%" || c="gate off"; [ "$MMAX" -lt 100 ] && m="limit $MMAX%" || m="gate off"
    [ "$r" = 0 ] && s="busy, new work waits" || s=free   # memory low: agents are refused, heavy runs wait, shell commands go on
    echo "cpu: $C% of total in use ($c), memory: $M% ($m), $F MB available (floor $FREE MB), in the queue: $(waiting): $s$(mem_top)"
    [ "$r" = 1 ] || [ "${2:-}" != --exit-code ] ;;   # it answered: 0, so a chain that ends here is no failed call
  run)
    shift; [ "${1:-}" != -- ] || shift
    [ $# -gt 0 ] || { echo "usage: agent-cpu-gate run -- <cmd> [args...]" >&2; exit 2; }
    L="${AGENT_HEAVY_LOCK:-/tmp/agent-heavy-run.lock}"; stop=$(($(now) + $(num "${AGENT_HEAVY_WAIT:-}" 3600)))
    lockfile "$L"
    exec 8<"$L" || exit 1
    if ! flock -n 8; then
      echo "heavy-run queue: waiting for $(cat "$L.holder" 2>/dev/null || echo "another heavy run")" >&2
      flock -w $((stop - $(now))) 8 || { echo "heavy-run queue: gave up waiting" >&2; exit 75; }
    fi
    while :; do
      left=$((stop - $(now))); [ "$left" -gt 0 ] || left=0
      admit "$left"; r=$?
      [ "$r" != 0 ] || break
      while [ "$r" = 2 ] && [ "$(now)" -lt "$stop" ]; do   # memory alone: wait outside the gate lock, other starts go on
        sleep "$WINDOW" 8<&-; mem_look; mem_low || continue 2
      done
      echo "heavy-run queue: gave up, CPU $C% (limit $MAX%), memory $M% (limit $MMAX%)" >&2; exit 75
    done
    { echo "$*" >"$L.holder"; chmod 0666 "$L.holder"; } 2>/dev/null
    "$@" 8<&-; exit $? ;;   # 8<&-: a process the command leaves running must not keep the lock
  *) sed -n '2,23s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
