#!/usr/bin/env bash
# Usage: tests/cpu-gate-test.sh <kit dir>
# agent-cpu-gate: allow, queue, wait-and-retry, look and stop commands, the first-message note, opt-out and fail-open on a fake /proc/stat and /proc/meminfo. A stub `sleep`
# moves the counters and the stub clock (`date`) forward: each call adds $T/step seconds and takes the next busy percent from $T/plan (the last one
# repeats) and the next memory percent from $T/mplan. The queue itself is tested with real processes at the end.
set -uo pipefail
KIT="${1:-}"; T="$(mktemp -d)"; fails=0
[ -f "$KIT/cpu-gate.sh" ] || { echo "usage: $0 <kit dir>"; exit 2; }
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
mkdir -p "$T/bin"; export AGENT_CPU_STAT="$T/stat" AGENT_MEMINFO="$T/meminfo" AGENT_GATE_LOCK="$T/gate.lock" XDG_STATE_HOME="$T/state" T
unset AGENT_CPU_MAX AGENT_MEM_MAX AGENT_CPU_WAIT
cat > "$T/bin/sleep" <<'S'
#!/usr/bin/env bash
next() { read -r v < "$1"; [ "$(wc -l < "$1")" -le 1 ] || sed -i 1d "$1"; echo "$v"; }
p="$(next "$T/plan")"; "$T/bin/mem" "$(next "$T/mplan")"
read -r b i < "$T/ticks"; b=$((b + p * 10)); i=$((i + 1000 - p * 10))
echo "$b $i" > "$T/ticks"; echo x >> "$T/sleeps"; echo $(($(cat "$T/clock") + $(cat "$T/step"))) > "$T/clock"
# idle time split over idle and iowait; guest (column 10) repeats user time and must not count twice
[ ! -e "$T/stat" ] || echo "cpu  $b 0 0 $((i - 100)) 100 0 0 0 $b 0" > "$T/stat"
S
printf '#!/bin/sh\necho "MemTotal: 10000 kB\nMemFree: 1 kB\nMemAvailable: $((10000 - $1 * 100)) kB" > "$T/meminfo"\n' > "$T/bin/mem"
printf '#!/bin/sh\ncat "$T/clock"\n' > "$T/bin/date"
chmod +x "$T/bin/"*
setup() { rm -rf "$T/state"; echo 20 > "$T/step"; printf '%s\n' "$@" > "$T/plan"; echo 10 > "$T/mplan"; "$T/bin/mem" 10; echo 1000 > "$T/clock"; echo "5000 9000" > "$T/ticks"; : > "$T/sleeps"; echo "cpu  5000 0 0 8900 100 0 0 0 5000 0" > "$T/stat"; }
mem() { printf '%s\n' "$@" > "$T/mplan"; "$T/bin/mem" "$1"; }
gate() { PATH="$T/bin:$PATH" sh "$KIT/cpu-gate.sh" "$@"; }
hook() { out="$(printf '{"hook_event_name":"PreToolUse","tool_name":"%s"}' "${1:-Agent}" | gate hook)"; rc=$?; }
prompt() { out="$(printf '{"hook_event_name":"UserPromptSubmit","transcript_path":"%s"}' "$1" | gate hook)"; rc=$?; }
stat_() { out="$(gate status "$@")"; rc=$?; }
allowed() { [ "$rc" = 0 ] && [ -z "$out" ]; }
denied() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny"' <<<"$out" >/dev/null; }
noted() { [ "$rc" = 0 ] && jq -e '(has("decision") | not) and (.hookSpecificOutput | .hookEventName == "UserPromptSubmit" and (.additionalContext | test("server is over a limit.*on low memory a new agent is refused at once.*Do not drop the task")))' <<<"$out" >/dev/null; }
cmd() { out="$(jq -nc --arg c "$1" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' | gate hook)"; rc=$?; }
sleeps() { wc -l < "$T/sleeps" | tr -d ' '; }

setup 20; hook; allowed && [ "$(sleeps)" = 1 ] && ok "CPU 20%: allowed after one window" || no "20%: $rc $out"
setup 60; hook; allowed && ok "CPU 60%: allowed (the limit itself is fine)" || no "60%: $rc $out"
setup 61; hook; denied && ok "CPU 61%: held back" || no "61%: $rc $out"
setup 10; mem 70; hook; allowed && ok "memory 70%: allowed" || no "mem 70: $out"
setup 10; mem 71; hook; denied && grep -q 'memory 71% (limit 70%)' <<<"$out" && ok "memory 71%: held back" || no "mem 71: $out"
# Many small processes of one name outweigh one big one: the holders are summed by name, with a count.
printf '#!/bin/sh\nfor i in 1 2 3 4 5 6 7 8; do echo "70000 mcp-x"; done\necho "300000 big-a"\necho "100000 node"\necho "2048 sh"\n' > "$T/bin/ps"; chmod +x "$T/bin/ps"
setup 10; mem 71; hook; grep -q 'Top memory by name: mcp-x 546 MB in 8, big-a 292 MB in 1, node 97 MB in 1\.' <<<"$out" && ok "refusal names the holders by name, summed" || no "holders: $out"
setup 10; mem 71; stat_; grep -q 'Top memory by name: mcp-x 546 MB in 8' <<<"$out" && ok "status names the holders when memory is low" || no "status holders: $out"
rm -f "$T/bin/ps"
setup 90; hook; denied && [ "$(sleeps)" = 30 ] && ok "busy: refused only after 600 s in the queue" || no "90%: $(sleeps) windows, $out"
grep -q 'waited 600 s in the queue.*CPU 90% (limit 60%), memory 10% (limit 70%).*goes back in the queue' <<<"$out" && ok "reason: numbers and the way out" || no "reason: $out"
grep -q 'This is a wait, not an error: do not drop the task' <<<"$out" && ! grep -qi 'refusals\|tell the owner' <<<"$out" && ok "reason: wait and send again, never stop (decision 51)" || no "reason says stop: $out"
setup 90 80 30; hook; allowed && [ "$(sleeps)" = 3 ] && ok "CPU gets free while waiting: allowed" || no "wait: $(sleeps) windows, $out"
setup 90 90 20; mem 90 40; hook Agent; allowed && [ "$(sleeps)" = 3 ] && ok "CPU and memory get free while waiting: agent allowed" || no "mem wait: $(sleeps) $out"
# decision 54: low memory holds agents, workflows and heavy runs, never a plain shell command; low = over the percent and under the floor
setup 10; mem 90; hook Bash; allowed && ok "memory 90%, shell command: not held" || no "mem bash: $(sleeps) $out"
setup 10; mem 90; AGENT_CPU_WAIT=0 hook Workflow; denied && grep -q 'memory 90% (limit 70%), 0 MB available (floor 1536 MB)' <<<"$out" && ok "memory 90%, workflow: held, numbers with the floor" || no "mem workflow: $out"
# the default floor, on an 8000 MB stand-in (CPU part off and no wait, so the sleep stub does not overwrite it)
avail() { printf 'MemTotal: 8192000 kB\nMemAvailable: %s kB\n' $(($1 * 1024)) > "$T/meminfo"; }
setup 10; avail 1400; AGENT_CPU_MAX=100 AGENT_CPU_WAIT=0 hook Agent; denied && grep -q '1400 MB available (floor 1536 MB)' <<<"$out" && ok "default floor: 1400 MB available, held" || no "floor 1400: $out"
setup 10; avail 1600; AGENT_CPU_MAX=100 AGENT_CPU_WAIT=0 hook Agent; allowed && ok "default floor: 1600 MB available, runs" || no "floor 1600: $out"
setup 10; mem 80; AGENT_MEM_FREE_MIN=1 hook Agent; allowed && ok "over the percent but above the floor (1 MB of 1 MB): agent allowed" || no "floor above: $out"
setup 10; mem 90; AGENT_MEM_FREE_MIN=1 AGENT_CPU_WAIT=0 hook Agent; denied && ok "over the percent and under the floor: agent held" || no "floor under: $out"
setup 10; mem 60; AGENT_MEM_FREE_MIN=999999 hook Agent; allowed && ok "under the percent: allowed whatever the floor" || no "under percent: $out"
setup 90; mem 90; AGENT_CPU_WAIT=0 hook Bash; denied && ok "CPU over: a shell command is still held" || no "cpu bash: $out"
setup 90; AGENT_CPU_WAIT=0 hook; denied && [ "$(sleeps)" = 1 ] && ok "AGENT_CPU_WAIT=0: refused at once" || no "no wait: $(sleeps) $out"
setup 90; echo 100 > "$T/step"; AGENT_CPU_WAIT=9999 hook; denied && [ "$(sleeps)" = 35 ] && ok "wait capped at 3500 s, under the hook timeout" || no "cap: $(sleeps)"
setup 70; AGENT_CPU_MAX=80 hook; allowed && ok "AGENT_CPU_MAX=80: 70% allowed" || no "max 80: $out"
setup 100; mem 99; AGENT_CPU_MAX=100 AGENT_MEM_MAX=100 hook; allowed && [ "$(sleeps)" = 0 ] && ok "both 100: gate off, no wait" || no "off: $out"
setup 100; AGENT_CPU_MAX=100 hook; allowed && ok "AGENT_CPU_MAX=100: CPU part off" || no "cpu off: $out"
setup 10; mem 95; AGENT_CPU_MAX=100 AGENT_CPU_WAIT=200 hook; denied && [ "$(sleeps)" = 0 ] && ok "CPU part off: memory still counts, refused at once" || no "mem only: $(sleeps) $out"
setup 10; mem 95; AGENT_MEM_MAX=100 hook; allowed && ok "AGENT_MEM_MAX=100: memory part off" || no "mem off: $out"
setup 90; AGENT_CPU_MAX=abc AGENT_CPU_WAIT=08 hook; denied && [ "$(sleeps)" = 30 ] && ok "bad values: defaults" || no "bad values: $(sleeps) $out"
setup 90; rm "$T/stat" "$T/meminfo"; AGENT_MEMINFO="$T/none" hook; allowed && ok "nothing readable: fails open" || no "fail open: $rc $out"
setup 10; out="$(echo 'not json' | gate hook)"; rc=$?; allowed && ok "bad input: fails open" || no "bad input: $rc $out"

# shell commands: no 2 s sample when the last one is fresh; agents always take one
setup 20 90; echo 2 > "$T/step"; hook Bash; hook Bash; allowed && [ "$(sleeps)" = 1 ] && ok "second command at once: last sample used" || no "quick: $(sleeps) $out"
echo 1008 > "$T/clock"; echo "cpu  5300 0 0 10600 100 0 0 0 0 0" > "$T/stat"; hook Bash; allowed && [ "$(sleeps)" = 1 ] && ok "command 6 s later: average since the last one, no sample" || no "delta: $(sleeps) $out"
hook Agent; [ "$(sleeps)" -gt 1 ] && ok "agent: always a fresh sample" || no "agent fresh: $(sleeps)"
setup 90; hook Bash; denied && ok "shell command: held back too" || no "bash: $out"
# look and stop commands are never held (decision 51); anything else in the command line is
for c in 'agent-cpu-gate status' 'ps aux --sort=-%mem | head -20' 'rtk ps -ef | grep node | wc -l' 'free -m && uptime' 'top -bn1 | head' 'kill 4242' 'pkill -f vitest'; do
  setup 90; cmd "$c"; allowed && [ "$(sleeps)" = 0 ] && ok "busy, passes at once: $c" || no "look/stop held: $c: $(sleeps) $out"
done
# cheap readers pass too, when every part of the command is one
for c in 'cat /x/deploy.log' 'tail -n 50 a.log 2>/dev/null | cut -c1-200' "cd /x && sed -n '10,20p' a.sh; wc -l a.sh" 'grep -nE "a|b(c)" a.log 2>&1 | head' 'ls -la; date; stat a' \
  'git -C /x status --short; git log --oneline -5; git diff --stat; git show HEAD:a; git rev-parse HEAD; git branch -a' '[ -e a.done ] && echo done || true' "$(printf 'cd /x\ntest -f a\nrtk cat a')" \
  'cat f' 'tail -n 5 f' 'grep -n x f | head' 'sed -n 5,9p f' "sed -n '5,\$p' f" 'ls -la d' 'git status' 'git log --oneline -5' 'git log -n 3 --format="%h %s" | cat' 'cd d && cat f' 'cat f 2>/dev/null' "grep -c '#' \"it's\"" \
  'ps aux | sort -k2 -rn | head' 'grep "a\.b" f &>/dev/null; echo ok'; do
  setup 90; cmd "$c"; allowed && [ "$(sleeps)" = 0 ] && ok "busy, reader passes at once: $c" || no "reader held: $c: $(sleeps) $out"
done
for c in 'npm test' 'rtk test npm test' 'cd /x && rtk test cargo test' 'ps aux; npm test' 'kill $(pgrep node)' 'ps aux > /tmp/x' 'head -c 1G /dev/zero | wc -c' 'top' \
  'cat a; npm test' 'cat a > b' 'echo x >> b' 'cat a | sh' 'cat a & npm test' 'find / -name a' 'rg -r /' 'grep -rn x /' 'grep --recursive x /' 'ls -lR /' 'sed -i s/a/b/ f' "sed -n '1e make' f" "sed -n '1,5w b' f" 'cat $(make)' 'cat <(make)' \
  'for f in a b; do cat $f; done' 'git push' 'git branch -D x' 'git log -S foo' 'git diff --output=x' 'echo "$(make)"' 'catalog build' "$(printf 'cat a\nmake')" \
  "$(printf "cd /x # it's the repo\nnpm test\necho 'done'")" "$(printf "cat a # x 'b\nnpm test\necho '")" "$(printf "echo 'a\nb'")" "$(printf 'cat a \\\n b')" 'echo "a $x '"'"'b" ; npm test ; echo '"'" \
  "sed -n 5,9p -e '1e make' f" 'sed -n 1p -f s.sed f' 'sed -n 5,9p -i f' "sed -n '5,9p;1e make' f" "git log '-Sfoo' --all" 'git log -p --all' 'git log --stat' 'git show "--output=x"' 'cat "/dev/zero" | sort' "cat '/dev'/zero" \
  "grep '-r' x ." 'grep -d recurse x /' 'grep --directories=recurse x /' 'grep -nd recurse x /' 'grep \-r x /' 'grep -{r,n} x /' "ls '-R' /" 'ls --recursive /' 'cat a | grep -r x /' 'cat a | sort -o b' 'cat a | sort --compress-program=make' 'cat a | sort -T /x'; do
  setup 90; AGENT_CPU_WAIT=0 cmd "$c"; denied && ok "busy, still held: $c" || no "not held: $c: $out"
done

# conversations
echo '{"type":"user","message":{}}' > "$T/new.jsonl"; { cat "$T/new.jsonl"; echo '{"parentUuid":null,"type":"assistant","message":{}}'; } > "$T/old.jsonl"
setup 90; prompt "$T/none.jsonl"; noted && grep -q 'CPU 90% (limit 60%)' <<<"$out" && [ "$(sleeps)" = 1 ] && ok "new conversation, busy: first message let in at once with a busy note" || no "new conv: $(sleeps) $out"
setup 90; prompt "$T/new.jsonl"; noted && ok "first message again, still busy: let in with the note, never blocked" || no "again: $out"
setup 10; mem 90; prompt "$T/none.jsonl"; noted && grep -q 'memory 90% (limit 70%)' <<<"$out" && ok "new conversation, memory over: note with the numbers" || no "conv mem: $out"
setup 20; prompt "$T/none.jsonl"; allowed && ok "new conversation, server free: silent" || no "conv free: $out"
setup 90; prompt "$T/old.jsonl"; allowed && [ "$(sleeps)" = 0 ] && ok "running conversation: never held back" || no "old conv: $out"
setup 90; prompt ""; allowed && ok "no transcript path: passes" || no "no path: $out"

setup 30; stat_; [ "$rc" = 0 ] && grep -q '^cpu: 30%.*memory: 10%.*queue: 0: free' <<<"$out" && ok "status: free, exit 0" || no "status free: $rc $out"
setup 75; stat_; [ "$rc" = 0 ] && grep -q '75%.*busy' <<<"$out" && ok "status: busy, it answered, exit 0" || no "status busy: $rc $out"
setup 75; stat_ --exit-code; [ "$rc" = 1 ] && grep -q '75%.*busy' <<<"$out" && ok "status --exit-code: busy, exit 1" || no "status flag busy: $rc $out"
setup 30; stat_ --exit-code; [ "$rc" = 0 ] && grep -q '30%.*free' <<<"$out" && ok "status --exit-code: free, exit 0" || no "status flag free: $rc $out"
setup 70; echo "900000005000 900000009000" > "$T/ticks"; echo "cpu  900000005000 0 0 900000008900 100 0 0 0 0 0" > "$T/stat"; AGENT_CPU_WAIT=0 hook
denied && grep -q "CPU 70% " <<<"$out" && ok "long uptime: large counters stay exact" || no "large counters: $out"
# shellcheck source=cpu-gate-part2.sh
. "$KIT/tests/cpu-gate-part2.sh"
# shellcheck source=cpu-gate-part3.sh
. "$KIT/tests/cpu-gate-part3.sh"
unset AGENT_CPU_STAT AGENT_MEMINFO; out="$(sh "$KIT/cpu-gate.sh" status)"
grep -Eq '^cpu: [0-9]+% .*memory: [0-9]+% ' <<<"$out" && ok "real /proc: $out" || no "real: $out"

# the queue, with real processes and a CPU counter that moves by the percent in $T/load until that file is gone
export AGENT_MEMINFO="$T/meminfo" AGENT_CPU_STAT="$T/stat"; "$T/bin/mem" 20; echo 90 > "$T/load"; : > "$T/out"
( (b=0; i=0; while p="$(cat "$T/load")"; do b=$((b + ${p:-50})); i=$((i + 100 - ${p:-50})); echo "cpu  $b 0 0 $i 0 0 0 0" > "$T/s"; mv "$T/s" "$T/stat"; sleep 0.2; done) >/dev/null 2>&1 & ); sleep 0.5
for id in 1 2 3; do (printf '{"hook_event_name":"PreToolUse","tool_name":"Agent"}' | sh "$KIT/cpu-gate.sh" hook > "$T/q$id"; echo "$id" >> "$T/out") & sleep 0.3; done
sleep 1; out="$(sh "$KIT/cpu-gate.sh" status)"; grep -q 'in the queue: 3: busy' <<<"$out" && ok "three waiting: status counts them" || no "count: $out"
[ ! -s "$T/out" ] && ok "nobody starts while busy" || no "started while busy"
echo 10 > "$T/load"; wait; [ "$(wc -l < "$T/out" | tr -d ' ')" = 3 ] && [ -z "$(cat "$T/q1" "$T/q2" "$T/q3")" ] && ok "server free: all three start, none refused" || no "release: $(cat "$T/out" "$T"/q?)"
echo 90 > "$T/load"; (printf '{"hook_event_name":"PreToolUse","tool_name":"Agent"}' | exec sh "$KIT/cpu-gate.sh" hook) & sleep 0.5; pkill -KILL -P $! 2>/dev/null; kill -KILL $! 2>/dev/null; { wait; } 2>/dev/null; sleep 2.5
out="$(sh "$KIT/cpu-gate.sh" status)"; grep -q 'in the queue: 0' <<<"$out" && ok "a killed waiter leaves the queue" || no "killed: $out"
rm "$T/load"; unset AGENT_CPU_STAT AGENT_MEMINFO

export AGENT_CPU_MAX=100 AGENT_MEM_MAX=100 AGENT_HEAVY_LOCK="$T/heavy.lock"; unset AGENT_HEAVY_WAIT
run_() { sh "$KIT/cpu-gate.sh" run "$@" >"$T/run.out" 2>"$T/run.err"; rc=$?; }
run_ -- sh -c 'exit 0'; [ "$rc" = 0 ] && ok "run: exit 0 passes through" || no "run 0: $rc"
run_ -- sh -c 'exit 3'; [ "$rc" = 3 ] && ok "run: exit 3 passes through" || no "run 3: $rc"
run_; [ "$rc" = 2 ] && grep -qi usage "$T/run.err" "$T/run.out" && ok "run: no command, usage, exit 2" || no "run bare: $rc"
: > "$T/marks"
for id in a b; do sh "$KIT/cpu-gate.sh" run -- sh -c 'echo s$0 >> "$1"; sleep 1; echo e$0 >> "$1"' "$id" "$T/marks" 2>/dev/null & done
wait
[ "$(wc -l < "$T/marks" | tr -d ' ')" = 4 ] && [ "$(sed -n 1p "$T/marks" | tr s e)" = "$(sed -n 2p "$T/marks")" ] \
  && [ "$(sed -n 3p "$T/marks" | tr s e)" = "$(sed -n 4p "$T/marks")" ] && ok "run: two concurrent runs do not overlap" || no "overlap: $(tr '\n' ' ' < "$T/marks")"
flock "$AGENT_HEAVY_LOCK" sleep 4 & holder=$!
sleep 0.5; AGENT_HEAVY_WAIT=1 run_ -- sh -c 'exit 0'
[ "$rc" = 75 ] && ok "run: wait timeout exits 75" || no "timeout: $rc"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
"$T/bin/mem" 90; AGENT_HEAVY_LOCK="$T/heavy2.lock" AGENT_MEMINFO="$T/meminfo" AGENT_MEM_MAX=70 AGENT_HEAVY_WAIT=1 run_ -- touch "$T/started"
[ "$rc" = 75 ] && [ ! -e "$T/started" ] && grep -q 'memory 90%' "$T/run.err" && ok "run: server over a limit, does not start, exit 75" || no "run busy: $rc $(cat "$T/run.err")"
rm -rf "$T"
[ "$fails" -eq 0 ]
