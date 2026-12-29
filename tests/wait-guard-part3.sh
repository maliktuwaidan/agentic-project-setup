# shellcheck shell=bash disable=SC2154,SC2016
# Part of wait-guard-test.sh, which sources it: how the shell words of a command are read, kills of a saved PID, and the CPU limit.
echo "by text, other spellings: refused"
for c in $'cd a && \\\n  pkill -f x' $'sudo \\\n pkill -f x' $'pgrep -f x | \\\n xargs kill' $'while \\\n pgrep -f x; do sleep 1; done' $'pkill \\\n \\\n -f x' \
  'p=$(pgrep -f x); for q in $p; do kill $q; done' 'p=$(pgrep -f x); echo "$p" | xargs kill' 'p=$(pgrep -f x); echo $p | xargs -r kill -9 --' 'p=$(pgrep -f x); echo $p | xargs -I{} kill {}' 'p=$(pgrep -f x); q=$p; r=${q%% *}; kill -9 "$r"' \
  'p=$(pgrep -f x); q=$(echo "$p" | head -1); kill -s TERM $q' 'read -r p < <(pgrep -f x); kill $p' 'mapfile -t p < <(pgrep -f x); kill "${p[@]}"' 'while read -r p; do kill "$p"; done < <(pgrep -f x)' 'p=1; p=$(pgrep -f x); kill $p' 'local p=$(pgrep -f x); kill $p' \
  'p=(1 $(pgrep -f x)); kill ${p[1]}' 'p+=($(pgrep -f x)); kill -- -${p[0]}' 'stop() { kill "$1"; }; stop $(pgrep -f x)' "p=\$(pgrep -f x); bash -c \"kill \$p\"" 'pgrep -f x | kill $(cat)' 'kill $(cat <(pgrep -f x))' 'kill $! $(pgrep -f x)' 'pgrep -f x | while read p; do sudo kill -9 $p; done' \
  'kill $(pgrep -P 1 -f x)' 'pkill -P "$(pgrep x)" -f x' 'pgrep -f x | xargs -I % kill -9 %' 'pgrep -f x | xargs -I %p kill %p' \
  'function stop { pkill -f x; }' $'function stop {\n  killall x\n}' 'function stop() { pkill -f x; }' "bash -ce 'pkill -f x'" "bash -cx 'pkill -f x'" "bash -c -- 'pkill -f x'" "bash -c -e 'pkill -f x'" "trap -- 'pkill -f x' EXIT" "eval -- 'pkill -f x'" \
  'case $1 in killall) pkill -f x;; esac' 'case $1 in a|killall) :;; esac; pkill -f x' 'case $1 in a) case $2 in killall) :;; esac; killall y;; esac' 'x=$(case $1 in a) pkill -f x;; esac)' '(case $1 in (a) :;; esac; pkill -f x)' $'case $1 in\n  a) b ;;\n  *) killall x\nesac' \
  'case $1 in @(a|b)) killall x;; esac' 'case $1 in a) b;& c) killall x;;& esac' '[[ a == b ]] && pkill -f x' '[[ $x =~ (a|b) ]]; killall x' 'while [[ $i < 5 ]]; do pgrep -f x; sleep 1; done' '[[ -n $(pkill -f x) ]]' \
  'killall() { :; }; pkill -f x' 'killall() { pkill -f x; }' $'a=(\n b\n)\npkill -f x' $'a=( $(pkill -f x)\n)' 'echo "a=("; pkill -f x' $'echo "a=("\npkill -f x'; do
  run "$c" '"agent_id":"a1"'; bytext && ok "by text: $c" || no "by text: $c -> ($rc) $out"
done
echo "a kill of a PID that comes from something else, and names that are no command"
for c in 'p=$(pgrep -f x); echo $p; make & q=$!; kill $q' 'pgrep -f x; kill 123' 'pgrep -f x; kill -9 %1 $!' 'pgrep -f x; kill -- -$$' 'pgrep -f x; kill -TERM -"$pid"' 'pgrep -f x; kill -s TERM "$pid"' 'pgrep -af x; kill $(cat app.pid)' 'p=$(cat app.pid 2>/dev/null); pgrep -f x; kill "$p"' \
  'p=$(<app.pid); pgrep -f x; kill "${p}"' 'a & p=""; p="$p $!"; pgrep -f x; for q in $p; do kill $q; done' 'a & p+=($!); pgrep -f x; kill "${p[@]}"' 'pgrep -f x; kill -l' 'p=$(pgrep -f x); kill -0 $p' 'pgrep -f x | xargs ps -p' \
  'kill $(pgrep -P $$ -f x)' 'pkill -P "$(cat f.pid)" -f x' 'pkill -P $(cat f.pid) -f x' 'lsof -ti:1 | xargs kill' \
  'case "$1" in start) a;; killall) b;; esac' 'case "$1" in start|killall) a;; esac' 'case "$1" in killall|stop) a;; esac' 'case "$1" in (killall) a;; esac' 'case "$1" in (a|killall) a;; (killall) b; esac' $'case "$1" in\n  # which\n  start) a ;;\n  killall | stop)\n    b ;;\nesac' \
  'x=$(case $1 in killall) a;; esac)' 'for i in 1; do case $i in killall) case a in pkill|killall) :;; esac;; killall) a; esac; done' 'case $1 in @(a|killall)) b;; esac' 'case $1 in a) b;;& killall) c;& killall) d;; esac' \
  'killall() { a; }' 'function killall { a; }' 'function killall() { a; }' $'pkgs=(\n jq\n killall\n)' $'local pkgs=( # list\n jq\n killall # two\n pkill -f\n)\necho' '[[ $x =~ (pkill|killall) ]]' '[[ $x == @(a|killall) ]]' $'if [[ $x == a ||\n killall == $x ]]; then b; fi' 'while ! [[ $x =~ ^(killall|b)$ ]]; do a; done'; do
  allow "$c" '"agent_id":"a1"'
done
echo "a hidden exit code: main session and subagent judged alike, also with a date after it"
for c in 'make gate; echo "exit $?"' 'make gate 2>&1 | tail -5' 'make gate 2>&1 | tee f'; do
  for end in '' '; date' ' && date +%T' $';\ndate -u; date'; do
    for a in "" a1; do bgx "$c$end" "$a"; grep -q 'hides its exit code' <<<"$out" && ok "deny ${a:-main}: $c$end" || no "deny ${a:-main}: $c$end -> $out"; done
    allow "$c$end" '"agent_id":"a1"'   # foreground: the output is read in the same call
  done
done
for c in 'make | tail -5; date' 'make | tee f && date'; do bgx "$c" a1; formof; [ -z "$form" ] && ok "no form, pipefail would not reach past the date: $c" || no "form: $c -> $form"; done
for c in 'git log | tail -5; date' 'make > f 2>&1' 'make | tail -5; date-gate.sh' 'make | tail -5; date; make b' 'make | tee f; rc=${PIPESTATUS[0]}; date; exit $rc' 'date | tee f' 'date'; do
  for a in "" a1; do bgx "$c" "$a"; [ -z "$out" ] && ok "allow ${a:-main}: $c" || no "allow ${a:-main}: $c -> $out"; done
done
bgx 'until [ -e f.done ]; do sleep 10; done; cat f' a1; [ -z "$out" ] && ok "allow: a subagent waits in the background" || no "background wait, subagent -> $out"
echo "each refusal of a hidden exit code names the accepted form"
names() { local r; r="$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$out" 2>/dev/null)"; [[ "$r" == *"hides its exit code"*'`set -o pipefail; <cmd> 2>&1 | tee <file>`'* && "$r" == *"$2"* ]] && ok "names the form: $1" || no "names the form: $1 -> $out"; }
for a in "" a1; do
  bgx 'make gate 2>&1 | tail -5' "$a"; names "${a:-main}, with a safe form" 'send it as it is:'
  bgx 'make gate | head -5' "$a"; names "${a:-main}, generic text" ''
  bgx 'make > o 2>&1; echo "exit $?" >> o; tail o' "$a"; names "${a:-main}, the code in the log of the job" ''
  bgx 'make | tail -5; date' "$a"; names "${a:-main}, a date after it" ''
  bgx 'pkill -f x; echo $?' "$a"; names "${a:-main}, with a kill by text" 'by text'
  bgx "$(rep 400 'make; ')echo \$?" "$a"; names "${a:-main}, longer than safe() reads" ''
done
run 'sleep 90; make; echo $?'; names "main, with a wait in the foreground" 'completion notice'
python3 -c 'import sys; print(open(sys.argv[1]).read().replace("\nmain()\n", "\ndef safe(cmd): raise TypeError\nmain()\n"))' "$KIT/wait-guard.py" > "$T/err.py"
out="$(python3 "$T/err.py" < "$T/in.json")"; names "an error in safe()" ''
echo "loop words are found in one pass"
deny 'for i in 1 2; do until grep -q x f; do sleep 1; done; done'
deny 'echo for a while; until grep -q x f; do sleep 1; done'
deny $'while a\n b\ndo\n sleep 20\ndone'
deny "until grep -q 'wait until ready' f; do sleep 2; done"
allow 'while a; do b; done; grep x f; sleep 5'
allow 'for i in a; do b; done; sleep 20; for j in a; do c; done'
quick '' false "$(rep 10000 'until ') done"
quick '' false "echo; do $(rep 10000 'until ')done"
quick '' false "$(rep 9000 'until x; do ')"
quick '' false "say \"$(rep 3000 'wait a while for it ')\"; done"
quick 'by text' false "$(rep 60 'eval ')pkill -f x"
quick 'by text' false "$(rep 5000 'eval ')pkill -f x"
quick 'by text' false "$(rep 21 'eval ')ls pgrep"   # deeper than anybody writes: refused unread
quick '' false "$(rep 9 'eval ')ls pgrep"
quick 'hides its exit code' true "$(rep 5000 'job >f;echo $?>>f;')tail f"   # the last 20 only
echo "all checks end by their CPU limit, and the refusal goes out"
for f in waits masked nodoc; do
  python3 -c 'import sys; print(open(sys.argv[1]).read().replace("\nmain()\n", "\ndef " + sys.argv[2] + "(cmd): re.fullmatch(\"(?:a|a)*b\", \"a\" * 60)\nmain()\n"))' "$KIT/wait-guard.py" "$f" > "$T/slow.py"
  cp "$KIT/wait_guard_procs.py" "$T/"
  GUARD="$T/slow.py" MS=4500 quick 'too long to check' "$([ $f = masked ] && echo true || echo false)" 'job; echo $?'
done
MS=4500 quick 'too long to check' true "$(rep 20000 '$(')$(rep 20000 ')'); job"
