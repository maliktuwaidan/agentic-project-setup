# shellcheck shell=bash disable=SC2015,SC2016,SC2154
# Part 2 of cpu-gate-test.sh (sourced: its stubs, setup, cmd, allowed, denied): the wider cheap filter, the guards before a wait, the hold log.
long() { printf 'cat a%.0s; ' $(seq "$1"); echo 'cat b'; }   # 7 characters each
for c in "jq -r '.a[] | select(.b > 1) | \"\\(.c)\"' f.json" 'cat f | jq .a | head -5' "rtk jq -c '.[0]' f" "jq '.a * 2 | .b?' f; ls *.json" \
  'gh pr view 12 --json state,title' "gh pr list --state open -L 5 --jq '.[].number'" 'gh pr checks 12' 'gh run view 34 --log-failed | tail -n 40' 'gh run list --branch=x; gh issue view 3 -R a/b' \
  'cat $F' 'cat "$F" | head -n "${N}"' 'D=/x/y; ls -la $D; cat "$D/a b.txt"' "F='a.log'
grep -n x \"\$F\"" 'git -C "$D" log --oneline -5 $B' 'echo =====; date' 'echo "=== x"; cat f' 'echo "=== $F ==="' "echo '\$(make)'" 'A=1' 'X=; echo "$X"'; do
  setup 90; cmd "$c"; allowed && [ "$(sleeps)" = 0 ] && ok "busy, passes at once: $c" || no "cheap held: $c: $(sleeps) $out"
done
setup 90; cmd "$(long 500)"; allowed && [ "$(sleeps)" = 0 ] && ok "cheap and long (3500 characters): passes at once" || no "long held: $out"
for c in "$(long 600)" "$(long 400); make" 'gh pr view 12 --web' 'gh pr view -w 12' 'gh pr view 12 -cw' 'gh pr checks 12 --watch' 'gh run watch 3' 'gh pr merge 3' 'gh api /x' 'gh own-extension list' 'gh pr view $(make)' \
  '$F' '$F a' '"$F" a' '${F} a' 'cat a; $F' 'cat a | $F' 'rtk $F' '/x/$F a' 'cat ${F:-a}' 'cat ${F%/*}' 'cat "${F:-$(make)}"' 'cat "`make`"' 'cat `make`' 'cat $((1+1))' "cat \$'a'" 'cat ${F[0]}' \
  'F=$(make)' 'F=`make`' 'F="$(make)"; cat $F' 'F=a make' 'F=1 cat a' 'F=-r; grep $F x /' 'F="-r"; grep $F x /' "F='a -r'; grep \$F /" 'F=(a b)' 'F+=a' 'cat $F > b' 'cat a # $F' 'while true; do cat $F; done' 'jqx .' 'jq . f > g' 'jq .a *.jsonl' "cat a; rtk jq -r '.a' /x/b?.json" \
  "$(printf 'cat a%s; ' $(seq 61))cat b" 'git log --oneline --stat' 'git log -U3' 'git show --stat -p --oneline' "echo '\$F'; '\$F'" 'cat "$F" & make' "echo \"\$F '\" ; make ; echo '"; do
  setup 90; AGENT_CPU_WAIT=0 cmd "$c"; denied && ok "busy, still held: ${c:0:60}" || no "not held: ${c:0:60}: $out"
done
# a variable never hides an option, a blank or a glob; only names that change no later command may be assigned
for c in 'N=5; head -$N f; tail -n$N f; tail -n "$N" f' 'cat f | head -c$N' 'echo "--- $F"; echo "-$F-"' "grep -n '^- ' f; grep -c '^--x' f" 'OUT=/x/a.log; tail -n 5 $OUT' 'sha1=ab; git show --stat $sha1' \
  'cat $HOME/a "$CLAUDE_PROJECT_DIR/b"; echo "$PATH"' 'N=3; cat /x/app-$N.log a-$N-b' 'W1=/x; WT=/y; ls $W1 $WT/a' "cat f | sort -t'|' -k2 | sort -t_" 'A=a; B=b; grep $A$B x' 'PID=12; kill $PID' 'TMP=/x; ls $TMP; URL=/x; echo $URL'; do
  setup 90; cmd "$c"; allowed && [ "$(sleeps)" = 0 ] && ok "busy, passes at once: $c" || no "cheap held: $c: $(sleeps) $out"
done
for c in 'A=r; grep -$A x /' 'B=R; ls -l$B /' 'A=r; grep -"$A" x /' 'A=r; grep "-$A" x /' 'A=r; grep -${A} x /' 'A=recursive; grep --$A x /' 'A=x; git log -$A' 'A=w; gh pr view -$A' 'A=r; cat a | rtk grep -$A x /' \
  'D=-; grep ${D}r x /' 'A=-; grep $A$B x /' 'X=; grep $X-r x /' 'grep "$X"-r x /' 'grep $X$Y-r x /' 'grep x$IFS-r /' 'echo -r; grep $_ x /' 'echo -r; grep ${_} x /' 'A=r; head -$A f -$A' \
  'A=$B; grep $A x /' 'A=x$B; cat $A' 'A=$B-r; grep $A x /' 'A=a B=-r; grep $B x /' "A='a '; grep \$A-r /" "A='a '\$B; cat \$A" "A=' '; grep x\$A-r /" 'A=a\ -r; grep $A /' "F='/x/*.jsonl'; jq .a \$F" 'A=$(make); cat $A' \
  'PATH=/x; cat f' 'path=/x; cat f' 'IFS=x; cat f' 'LD_PRELOAD=/x/a.so; cat f' 'BASH_ENV=/x; cat f' 'ENV=/x; cat f' 'GIT_DIR=/x; git status' 'GREP_OPTIONS=x; grep a f' 'LS_COLORS=x; ls' 'PAGER=/x/a; git log -5' 'GIT_PAGER=/x/a; git log -5' 'GH_PAGER=/x/a; gh pr view 3' 'HOME=/x; git status' 'http_proxy=x; gh pr view 3' '_=x'; do
  setup 90; AGENT_CPU_WAIT=0 cmd "$c"; denied && ok "busy, hidden by a variable, held: $c" || no "not held: $c: $out"
done
# more read-only parts, each with its own option allow list (measured on held calls: the forms that waited most)
for c in "git grep -n -A22 'def first_request' HEAD -- '*.py' | cut -c1-260" 'cd /x && git status --short | head; git log --oneline -3; git ls-files a' 'cd /x && git status -sb | head -3; grep -c x f | tr -d a' 'cd /x && cat scripts/a.sh; cat b | sort | uniq -c' \
  'git grep -lE "a|b" -- docs tests' 'git grep -n -e a -e b HEAD' 'git --no-pager -C /x grep -nI -m 5 a b' 'git ls-files' "git ls-files -s -- '*.sh' | wc -l" 'git merge-base --is-ancestor a HEAD && echo yes' 'git merge-base a b' 'git check-ignore -v a b' \
  'git worktree list' 'git worktree list --porcelain | grep -c x' 'git remote -v' 'git remote' "git branch --list 'a/*' -v" 'git branch -r --contains HEAD' 'git branch --no-merged main' \
  "tr '\\n' ' '" "cat f | tr -s ' ' | tr a-z A-Z" 'sort | uniq -c | sort -rn' 'cat f | uniq' 'command -v jq' 'command -v jq >/dev/null 2>&1 && echo ok' 'which -a jq git' 'df -h /x' "ss -ltnp 'sport = :80'" 'ss -s4; ss' 'diff a b' 'diff -qw -U3 a b | head' \
  "printf '%s\\n' a -b" "printf '%-20s %5.1f%%\\n' \"\$F\" 3" 'printf =====' 'rtk bypass grep -n x f' 'rtk bypass git status --short; rtk bypass cat f' "$(printf 'cat a &&\n  cat b |\n  head')" 'cat a;'; do
  setup 90; cmd "$c"; allowed && [ "$(sleeps)" = 0 ] && ok "busy, passes at once: $c" || no "cheap held: $c: $(sleeps) $out"
done
for c in 'git grep -O a' 'git grep -Ovim a' 'git grep -nO a' 'git grep --open-files-in-pager=/x/a a' 'git grep --op=/x/a a' 'git grep --no-index a /' 'git grep --textconv a' 'git grep --ext-grep a' 'git grep --untracked a' 'git grep -f a' 'git grep -r a' 'git grep a b c d' 'git grep -e a b c d e' 'git grep a $(git rev-list --all)' \
  'git grep -e -Oa' 'A=O; git grep -$A x' 'git -c core.pager=/x/a grep a' 'git -c alias.x=!make ls-files' 'git ls-files -o' 'git ls-files -co --exclude-standard' 'git ls-files --eol' 'git merge-base --octopus a b' 'git merge-tree a b' 'git merge a' 'git check-ignore --stdin' 'git check-ignore --no-index a' \
  'git worktree' 'git worktree add /x' 'git worktree list add' 'git worktree remove /x' 'git worktree prune' 'git remote update' 'git remote -v update' 'git remote show origin' 'git remote add a b' 'git remote prune a' 'git branch a' 'git branch -a b c' 'git branch --list a -D b' 'git branch --show-current a' 'git branch --merged a -m b' 'git branch --edit-description' \
  'tr a b > c' 'tr --x a' 'tra a' 'uniq a b' 'uniq -c a b' 'uniq *' 'uniq a' 'uniq --group a' 'command make' 'command -p make' 'command -pv make -x' 'command' 'which --read-alias a' 'whichever a' 'df --output=x' 'dfx' 'ss -K dst a' 'ss -lK' 'ss -D a' 'ss -tE' 'ss -F a' 'ss --kill' \
  'diff -r a /' 'diff -qr a /' 'diff --recursive a /' 'diff -l a b' 'diff --paginate a b' 'diff --to-file=a b' 'diff a b > c' 'diff a /dev/zero' "printf -v PATH a" "printf '%n' PATH" "printf '%99999999d' 1" "printf '%*d' 99999999 1" "printf '%.99999999d' 1" 'F=%99999999d; printf $F 1' 'printf a > b' 'printf' \
  'rtk bypass make' 'rtk bypass test npm test' 'rtk bypass rtk test npm test' 'rtk bypass bypass cat a' 'rtk bypass --skip-env cat a' 'rtk bypass $F' 'rtk bypass find / -name a' "$(printf 'cat a &&\n  make')" "$(printf 'cat a |\n  sh')" 'cat a;; make' \
  'awk 1 f' 'xargs cat' 'cat a | tee b' "sed 's/a/b/' f" 'timeout 5 cat a'; do
  setup 90; AGENT_CPU_WAIT=0 cmd "$c"; denied && ok "busy, dangerous neighbour held: $c" || no "not held: $c: $out"
done
# the filter itself stays fast on 4000 characters: the forms that make a regex backtrack (limit 1 s here: a loaded test machine)
rep() { printf "$1%.0s" $(seq "$2"); }
for c in "git show$(rep ' a' 1990)!!(" "cat a$(rep ' ' 3990)b" "$(rep ';' 3990)a" "$(rep 'ps;' 1330)ps" "echo \"$(rep a 3980)(" "$(rep '"$a' 1300)" "grep$(rep ' -a' 1300) (" "ls$(rep ' -a' 1300) -" "cat -$(rep a 3900)" "cat $(rep '$a' 480)" "$(rep a 3900)=(" \
  "git grep$(rep ' -n' 1300) -O" "git grep$(rep ' -e a' 780) -O" "git grep -- $(rep ' a' 1950) -" "git branch$(rep ' --list a' 390) -D" "tr$(rep ' a' 1950) -" "diff$(rep ' -U1' 950) -r" "printf $(rep '%%s' 1950)%n" "$(printf 'git ls-files -s -- aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa%s; ' $(seq 59))ps"; do
  setup 10; s=$(command date +%s%N); AGENT_CPU_MAX=100 AGENT_MEM_MAX=100 cmd "$c"; ms=$((($(command date +%s%N) - s) / 1000000))
  allowed && [ "$ms" -lt 1000 ] && ok "filter worst case ${c:0:12}: $ms ms" || no "filter slow ${c:0:12}: $ms ms $out"
done

# guards beside the script: asked once, just before a real wait
G="$T/g"; mkdir -p "$G"; cp "$KIT/cpu-gate.sh" "$G/agent-cpu-gate"; cp "$KIT/lib/cpu-gate.jq" "$G/agent-cpu-gate.jq"; chmod +x "$G/agent-cpu-gate"; HL="$T/state/agent-stack/cpu-holds.log"
guard() { printf '#!/bin/sh\necho "%s" >> "$T/asked"\n%s\n' "$1" "$2" > "$G/$1"; chmod +x "$G/$1"; }
ghook() { : > "$T/asked"; out="$(jq -nc --arg t "$1" --arg c "${2:-}" '{hook_event_name:"PreToolUse",tool_name:$t,tool_input:{command:$c}}' | PATH="$T/bin:$PATH" "$G/agent-cpu-gate" hook)"; rc=$?; }
asked() { tr '\n' ' ' < "$T/asked"; }
DENY='echo "{\"hookSpecificOutput\": {\"hookEventName\": \"PreToolUse\", \"permissionDecision\": \"deny\"}}"'
guard agent-call-cap "$DENY"
setup 90; ghook Bash 'make'; denied && [ -z "$(asked)" ] && ok "agent-call-cap is never asked (it counts calls)" || no "call-cap asked: $(asked)"
guard agent-wait-guard 'cat > "$T/event"; [ ! -e /proc/self/fd/9 ] || echo leak >> "$T/asked"'; guard agent-context-nudge ''; guard agent-secret-guard "$DENY"
setup 90; ghook Bash 'make x'; allowed && [ "$(sleeps)" = 1 ] && [ ! -e "$HL" ] && ok "a guard refuses: the gate ends after its first look, no output, no hold line" || no "guard refusal: $(sleeps) $out"
[ "$(asked)" = 'agent-wait-guard agent-secret-guard ' ] && [ "$(jq -r .tool_input.command "$T/event")" = 'make x' ] && ok "a guard gets the same event, not the queue lock" || no "guards asked: $(asked)"
setup 10; ghook Bash 'make'; allowed && [ -z "$(asked)" ] && ok "the gate passes at once: no guard runs" || no "asked while free: $(asked)"
: > "$T/gate.lock"; flock "$T/gate.lock" /bin/sleep 20 & holder=$!
command sleep 0.3; s=$SECONDS; setup 10; ghook Bash 'make'; allowed && [ $((SECONDS - s)) -lt 6 ] && ok "queue lock held, a guard refuses: no wait" || no "lock held: $((SECONDS - s)) s $out"
pkill -P "$holder" 2>/dev/null; kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
guard agent-secret-guard "$DENY; exit 1"; guard agent-wait-guard 'PATH=/usr/bin:/bin; sleep 20'; guard agent-context-nudge 'echo "{\"hookSpecificOutput\": {\"additionalContext\": \"deny\"}}"'
setup 90; s=$SECONDS; ghook Agent; denied && [ "$(sleeps)" = 30 ] && [ $((SECONDS - s)) -lt 15 ] && ok "a guard that hangs, fails or only talks changes nothing" || no "bad guards: $((SECONDS - s)) s $(sleeps) $out"
[ "$(asked)" = 'agent-wait-guard agent-secret-guard agent-context-nudge ' ] && ok "guards run once per call, not once per look" || no "asked again: $(asked)"
rm -f "$G"/agent-wait-guard "$G"/agent-secret-guard "$G"/agent-context-nudge "$G"/agent-call-cap

# hold log: a wait in the queue or on a limit, never the 2 s sample of a call that passes; never an argument, a path or an assignment
line() { sed -n '$p' "$HL" 2>/dev/null | cut -d' ' -f2-; }
setup 20; cmd 'make x'; [ ! -e "$HL" ] && ok "one sample, server free: no hold line" || no "sample logged: $(line)"
setup 90 90 20; cmd 'make x'; [ "$(line)" = '40 Bash make started' ] && [ "$(stat -c %a "$HL")" = 600 ] && ok "held, then started: $(cat "$HL"), mode 0600" || no "hold line: $(line)"
setup 90; hook Agent; [ "$(line)" = '580 Agent - held' ] && ok "held to the end, an agent: $(line)" || no "held line: $(line)"
i=0; for c in 'API_TOKEN=fake-0000 make' 'API_TOKEN=/x/fake make' '"/x/fake dir/run" a' '$FAKE/run' '/x/Fake' "$(rep a 40) fake" 'rtk /x/fake-dir/run.sh a' '  rtk make fake'; do
  i=$((i + 1)); want=-; [ "$i" -lt 7 ] || want=run.sh; [ "$i" -lt 8 ] || want='make'
  setup 90 20; cmd "$c"; [ "$(line)" = "20 Bash $want started" ] && ok "hold line keeps only the program name: $want" || no "hold privacy: $c: $(line)"
done
setup 90 20; mkdir -p "${HL%/*}"; for i in $(seq 7000); do echo "$i 20 Bash make-something started"; done > "$HL"; cmd make
[ "$(wc -c < "$HL")" -lt 150000 ] && [ "$(line)" = '20 Bash make started' ] && [ "$(sed -n 1p "$HL" | cut -d' ' -f1)" -gt 3000 ] && ok "hold log over 200 KB: the oldest half is dropped" || no "cap: $(wc -c < "$HL") $(line)"
setup 90 20; mkdir -p "$HL"; cmd make; allowed && ok "a hold log that cannot be written changes nothing" || no "log unwritable: $rc $out"

# memory alone is over its limit: a new agent or workflow is refused at once, waiting frees no memory; CPU over: the queue as before
WAY='small task: do it here; else end idle sessions or send the call again later'
printf '#!/bin/sh\necho "300000 big-a"\n' > "$T/bin/ps"; chmod +x "$T/bin/ps"
for t in Agent Workflow; do
  setup 10; mem 90; hook "$t"; denied && [ "$(sleeps)" = 1 ] && grep -q "CPU 10% (limit 60%), memory 90% (limit 70%), 0 MB available (floor 1536 MB)\. Top memory by name: big-a 292 MB in 1\..*$WAY.*do not drop the task" <<<"$out" \
    && ! grep -q 'waited\|back in the queue' <<<"$out" && ok "memory alone, $t: refused after one look, numbers, holders, the way out" || no "at once $t: $(sleeps) $out"
  [ ! -e "$HL" ] && ok "refused at once, $t: no hold line" || no "at once logged: $(line)"
done
rm -f "$T/bin/ps"
guard agent-wait-guard ''; setup 10; mem 90; ghook Agent; denied && [ -z "$(asked)" ] && ok "refused at once: no wait, so no guard is asked" || no "at once, guards: $(asked) $out"; rm -f "$G/agent-wait-guard"
setup 90 90 10; mem 90; hook Agent; denied && [ "$(sleeps)" = 3 ] && grep -q "$WAY" <<<"$out" && ok "CPU gets free, memory does not: the wait ends there" || no "cpu then mem: $(sleeps) $out"
setup 90; mem 90; hook Agent; denied && [ "$(sleeps)" = 30 ] && grep -q 'waited 600 s in the queue' <<<"$out" && ok "CPU and memory over: the queue wait as before" || no "both over: $(sleeps) $out"
setup 10; "$T/bin/mem" 90; s=$SECONDS; out="$(echo '{"hook_event_name":"PreToolUse","tool_name":"Agent"}' | timeout 9 sh "$KIT/cpu-gate.sh" hook)"; rc=$?
denied && [ $((SECONDS - s)) -lt 5 ] && ok "refused at once in real time: $((SECONDS - s)) s with the default AGENT_CPU_WAIT" || no "real time: rc $rc, $((SECONDS - s)) s $out"

# memory changes during the 2 s CPU sample: the value after the sample decides, never the one before it
turn() { setup 10; "$T/bin/mem" "$1"; echo "$2" > "$T/mplan"; }   # turn <percent before the sample> <percent after it>
turn 20 90; hook Agent; denied && [ "$(sleeps)" = 1 ] && grep -q 'memory 90% (limit 70%)' <<<"$out" && ok "memory falls during the sample: agent refused" || no "stale memory, agent: $(sleeps) $out"
turn 20 90; rm -f "$T/ran"; out="$(AGENT_HEAVY_WAIT=0 AGENT_HEAVY_LOCK="$T/heavy4.lock" gate run -- touch "$T/ran" 2>&1)"; rc=$?
[ "$rc" = 75 ] && [ ! -e "$T/ran" ] && grep -q 'memory 90%' <<<"$out" && ok "memory falls during the sample: the heavy run does not start" || no "stale memory, run: rc $rc $out"
turn 90 20; hook Agent; allowed && [ "$(sleeps)" = 1 ] && ok "memory is freed during the sample: agent not refused" || no "stale memory, refusal: $(sleeps) $out"
# the wait for the queue lock runs out: the text names the limit that is passed
flock "$T/gate.lock" /bin/sleep 20 & holder=$!
command sleep 0.3; setup 10; mem 90; AGENT_CPU_WAIT=1 hook Agent; denied && grep -q "$WAY" <<<"$out" && ! grep -q 'waited' <<<"$out" && ok "queue lock never free, memory alone low: the memory text" || no "lock wait, memory: $out"
setup 90; mem 90; AGENT_CPU_WAIT=1 hook Agent; denied && grep -q 'waited 1 s in the queue' <<<"$out" && ok "queue lock never free, CPU over too: the queue text" || no "lock wait, CPU: $out"
pkill -P "$holder" 2>/dev/null; kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null

# a heavy run that waits for memory: real processes and time; it keeps the heavy-run lock, never the start queue
setup 10; "$T/bin/mem" 90; export AGENT_CPU_MAX=100 AGENT_HEAVY_LOCK="$T/heavy3.lock"; rm -f "$T/ran"
sh "$KIT/cpu-gate.sh" run -- touch "$T/ran" 2>/dev/null & runner=$!
command sleep 1; free=0; for _ in 1 2 3 4 5 6; do flock -n "$T/gate.lock" true && free=$((free + 1)); command sleep 0.5; done
[ "$free" = 6 ] && [ ! -e "$T/ran" ] && ok "a run waits for memory: the start queue stays free" || no "run holds the queue: free $free of 6"
flock -n "$AGENT_HEAVY_LOCK" true && no "the heavy-run lock is free while a run waits" || ok "a run waits for memory: it keeps the heavy-run lock"
s=$SECONDS; out="$(printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"make"}}' | AGENT_CPU_WAIT=3 sh "$KIT/cpu-gate.sh" hook)"; rc=$?
allowed && [ $((SECONDS - s)) -le 1 ] && ok "a run waits for memory: a shell command starts at once" || no "command held by the run: $((SECONDS - s)) s $out"
"$T/bin/mem" 20; wait "$runner"; [ -e "$T/ran" ] && ok "memory is free again: the run starts" || no "the run never started"
unset AGENT_CPU_MAX AGENT_HEAVY_LOCK
