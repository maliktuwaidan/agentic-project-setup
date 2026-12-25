#!/usr/bin/env bash
# agent-wait-guard: PreToolUse Bash hook, main session only: denies a polling wait loop and a background call that hides its exit code.
# Each case writes one hook event to a file and checks deny or allow.
# Usage: bash tests/wait-guard-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
T="$(mktemp -d)"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
run() { # run <command> [json extra fields] [env...]; sets out, rc
  local c="$1" extra="${2:-}"; shift 2 2>/dev/null || shift $#
  jq -nc --arg c "$c" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' | jq -c ". + {${extra}}" > "$T/in.json"
  out="$(env "$@" python3 "$KIT/wait-guard.py" < "$T/in.json" 2>&1)"; rc=$?
}
denied() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny" and (.permissionDecisionReason | contains("completion notice"))' <<<"$out" >/dev/null; }
deny() { run "$@"; denied && ok "deny: $1" || no "deny: $1 -> ($rc) $out"; }
allow() { run "$@"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "allow: $1 ${2:-}" || no "allow: $1 ${2:-} -> ($rc) $out"; }

DENY=(
  'until grep -q DONE out.log; do sleep 10; done'
  "timeout 170 sh -c 'until grep -q x f; do sleep 10; done'"
  'while ! [ -e f.done ]; do sleep 5; done'
  'until [ -f out.done ]; do sleep 2; done; cat out'
  'while ! test -s out.log; do sleep 3; done'
  'while ! rg -q ready out.log; do sleep 3; done'
  'for i in $(seq 1 28); do git diff --quiet && break; sleep 20; done'
  'until curl -sf localhost:4001/health; do sleep 15; done'
  'sleep 150; gh run view 1'
  'make start && sleep 2m && cat out.log'
)
echo "main session: polling loops"
for c in "${DENY[@]}"; do deny "$c"; done
echo "subagent (agent_id set): allowed"
for c in "${DENY[@]}"; do allow "$c" '"agent_id":"a1"'; done
echo "other allowed commands"
allow 'until curl -sf localhost:4001/health; do sleep 1; done'
allow 'sleep 5'
allow 'grep -n until file'
allow 'for i in 1 2 3; do sleep 1; done'
allow "$(printf '%s' 'until grep -q DONE out.log; do sleep 10; done')" '"agent_id":""' AGENT_WAIT_GUARD=0
allow 'sleep 45; curl -s localhost:4001/health'
allow 'sleep 300 &'
allow 'echo "then sleep 90"; grep -n "sleep 120" run.sh'
allow "$(printf 'cat > w.sh <<EOF\nfor i in 1 2; do\n  sleep 30\ndone\nsleep 90\nEOF')"
allow 'npm test -- --sleep 100'
bg() { jq -nc --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c,run_in_background:true}}' | python3 "$KIT/wait-guard.py"; }
for c in 'for i in $(seq 1 28); do gh pr checks 1 && break; sleep 20; done' 'sleep 150; gh run view 1' 'until [ -e f.done ]; do sleep 10; done'; do
  out="$(bg "$c")"; [ -z "$out" ] && ok "allow: background wait: $c" || no "background wait: $c -> $out"
done
echo "background call that throws its exit code away"
MASKED=(
  'make gate > g.log 2>&1; echo "exit $?"'
  'make gate > g.log 2>&1; echo "exit $?"; tail -20 g.log'
  'make gate > g.log 2>&1; echo "exit $?" >&2'
  'make gate > g.log 2>&1; echo $? 2>/dev/null'
  'make gate > g.log 2>&1; echo $? > g.done; echo "exit $?"'
  '(make gate; printf "rc=%s\n" $?) > g.log 2>&1'
  'make gate; echo "exit $?"; exit 0'
  'make gate; echo "exit $?"; exit $?'
  'make gate 2>&1 | grep x | tail -8; echo "rc=${PIPESTATUS[0]}"'
  "$(printf 'make gate\necho "exit $?"\ngrep -c PASS g.log')"
  'f=g.txt; make gate > $f 2>&1; echo "EXIT $?" | tee -a $f'
  'make gate 2>&1 | tee g.log'
  'cd /x && make gate 2>&1 | tail -20'
  '{ make a; make b; } 2>&1 | head -5'
  'git push origin x 2>&1 | tail -3'
  "$(printf 'make gate \\\n  2>&1 | tee g.log')"
  "$(printf 'python3 - <<EOF 2>&1 | tail -3\nprint(1)\nEOF')"
  'cd /x && ./gate.sh 32 --dir y 2>&1 | tail -40 | cut -c1-400'   # a filter after the tail
  "$(printf 'cat a > b\ncd /x && make gate 2>&1 | tail -25 | grep -v ok')"
  'make gate 2>&1 | cut -c1-300'
  'set -o pipefail; make gate > g.log 2>&1; echo "exit $?"; tail g.log'
  'set -o pipefail; make gate > t/g.log 2>&1; echo "exit $?" >> t/g.log; tail -25 t/g.log | cut -c1-250'   # the code goes in the log of the job, then a reader ends the call
  'make gate > "$f" 2>&1; echo "exit $?" >> "$f"; grep -vE "^ok" "$f" | tail'
  'make > "t/o" 2>&1; echo "exit $?" >> t/o; cat t/o'
  'make | tail -5'
  'make 2>&1 | tail -20 | cut -c1-200'
  'make | tee f | tail'
  'zcat d.gz | psql x 2>&1 | tail -5'
  'cat f | ./run | tail'
  'find . -name x | xargs make | tail'
  './dump | sed s/a/b/ | psql x | tail'   # a command after one filter, hidden by the last one
  'env A=1 make | tail'   # a prefix or an env in front does not make it a read
  'sudo timeout 60 make | tail'
  'docker compose up | tail'
  'git branch -D x | cat'
)
KEPT=(
  'make gate > g.log 2>&1'
  'make gate > g.log 2>&1; echo $? > g.done'
  'make gate > g.log 2>&1; echo "rc=$?" >>"$f"; tail g.log'
  'python3 -m http.server 8000'
  'set -o pipefail; make gate 2>&1 | tee g.log'
  'make gate > g.log 2>&1; rc=$?; tail g.log; exit $rc'
  'make gate; rc=$?; echo "exit $?"; exit "$rc"'
  'make gate; rc=$?; echo "was $?"; [ $rc = 0 ]'
  'make gate | tee g.log; exit ${PIPESTATUS[0]}'
  'set -e; make gate; echo "exit $?"'
  'v=$(git tag | tail -1); make release V=$v'
  'git log | tail -3; make gate > g.log 2>&1'
  'tail --pid=4242 -f /dev/null; grep -n FAIL g.log | head -5'
  'rm -rf build; df -h / | tail -1'
  "git commit -m 'drop; echo \$? and | tee f'"
  'git commit -m "a; echo $? | tail -1"'
  "$(printf 'cat > w.sh <<EOF\nmake; echo "exit $?"\nmake | tail -3\nEOF')"
  "$(printf 'make gate # not: x; echo $? | tail')"
  "$(printf "cat > w.sh <<'END-X'\nmake; echo \$?\nEND-X")"
  'git -C /x log | head -5'
  'gh run list | head -5'
  'cat g.log | tail -40 | cut -c1-400'
  'set -o pipefail; make gate 2>&1 | tail -40 | cut -c1-400'
  'make gate > g.log 2>&1; echo "exit $?" >> g.log'
  'make gate > g.log 2>&1; rc=$?; echo "exit $?" >> g.log; tail g.log | cut -c1-200; exit $rc'
  'make gate 2>&1 | grep -q PASS'
  'sha256sum f | cut -c1-9'
  'zcat d.sql.gz | sed s/a/b/ | psql x'   # the last stage does the work: its code is the notice
  'openssl rand -hex 8 | tr -d x | docker login --password-stdin'
  'cut -c1 f | sort | xargs -n1 ./go'
  'yes | head -5 | make'
  'git ls-files | wc -l' 'git grep foo | wc -l' "git branch -a | sed 's/x//'" 'docker ps | sort' 'docker compose logs -f | cut -c1-200'   # plain reads
  'docker compose -f a.yml logs web | tail' 'kubectl get pods | sort' 'kubectl -n x get pods | sort' 'journalctl -f | sed '"'s/a/b/'" 'env | sort' 'zcat f | wc -l'
  'timeout 60 git log | tail' 'timeout -k 5 60s journalctl -f | cut -c1-9' 'sudo journalctl -u x | tail' 'sudo -u x ls | wc -l' "LC_ALL=C A='b c' sort f | uniq" '(git log | head -5)'
  'make > o 2>&1; echo "exit $?" >> o; touch o.done'   # the marker is for a reader that waits
  'a > s; make > o 2>&1; echo rc=$? >> s; make2 > o2 2>&1'
  'make > "$D/o" 2>&1; echo rc=$? >> "$D/s"; tail "$D/o"'   # a code file of its own
)
bgx() { jq -nc --arg c "$1" --arg a "$2" '{tool_name:"Bash",agent_id:$a,tool_input:{command:$c,run_in_background:true}}' > "$T/in.json"; out="$(env AGENT_WAIT_GUARD="${3:-1}" python3 "$KIT/wait-guard.py" < "$T/in.json" 2>&1)"; }
for c in "${MASKED[@]}"; do bgx "$c" ""; grep -q '"deny"' <<<"$out" && grep -q 'set -o pipefail' <<<"$out" && ok "deny masked: $c" || no "deny masked: $c -> $out"; done
for c in "${KEPT[@]}"; do bgx "$c" ""; [ -z "$out" ] && ok "allow kept: $c" || no "allow kept: $c -> $out"; done
for c in "${MASKED[@]}"; do bgx "$c" a1; [ -z "$out" ] && ok "allow masked in a subagent: $c" || no "subagent: $c -> $out"; done
bgx "${MASKED[0]}" "" 0; [ -z "$out" ] && ok "allow: masked, guard off" || no "guard off -> $out"
for c in "${MASKED[@]}"; do allow "$c"; done   # foreground: the output is read in the same call
body="$(for _ in $(seq 300); do printf 'while (x) {\n  do { y(); } while (z);\n}\n'; done)"
start=$SECONDS; allow "$(printf "cat > a.js <<'EOF'\n%s\nEOF" "$body")" >/dev/null
[ $((SECONDS - start)) -lt 3 ] && [ -z "$out" ] && ok "allow: a 12 KB heredoc with loops, in time" || no "12 KB heredoc: $((SECONDS - start)) s, $out"
echo "foreground tail that waits"
TAILS=(
  'tail --pid=4242 -f /dev/null' 'tail --pid 4242 g.log' 'tail --pid "$P" g.log' 'tail -f g.log' 'tail -F g.log' 'tail --follow g.log' 'tail --follow=name g.log' 'tail --retry g.log'
  'tail -fn5 g.log' 'tail -n5f g.log' 'tail -5f g.log' 'tail -n 5 -f g.log' 'tail g.log -f' 'rtk tail -f g.log' 'sudo -u x tail -f g.log' 'sudo timeout 90 tail -f g.log' '/usr/bin/tail -f g.log'
  'timeout 170 tail --pid=4242 -f /dev/null; cat g.log' 'timeout 60 tail -f g.log' 'timeout 2m tail -f g.log' 'timeout -k 5 1h tail -f g.log' 'timeout 0 tail -f g.log'
  'cd /x && tail -f g.log | grep -m1 ok' 'cat f | tail -f' 'make > g.log & tail -f g.log' 'if tail --pid=4 g.log; then make; fi' '(tail -f g.log)' 'tail -f g.log 2>&1 && make &> o' 'tail -f a; make &'
  "$(printf 'make\ntail -f \\\n  g.log')"
)
NOTAIL=(
  'echo "tail -f g.log"' "grep 'tail -f x' run.sh" 'make # then tail -f g.log' "$(printf 'cat > w.sh <<EOF\ntail -f g.log\nEOF')"
  'tail -n 5 file-f' 'tail -n 5 g.log | grep -f pats' 'tail -5 g.log; rm -f x' 'make | tail -3 && git commit -F m.txt' 'grep tail -f pats' 'tail -n 5 -- -f' 'git log --follow tail' 'head -5 tail -f'
  'tail -f g.log &' 'cd /x && tail -f g.log | grep ok > o 2>&1 & sleep 3; cat o' '(tail -f g.log) > o 2>&1 &' '{ tail -f "${f}"; make; } > o 2>&1 &' 'tail -f ${f} &' 'for f in a b; do tail -f $f; done > o &'
  'timeout 30 tail -f g.log' 'timeout 59s tail -f g.log | grep ok' 'timeout 0.5m tail --pid=4 g.log' 'sudo timeout -s KILL 5 tail -f g.log'
)
for c in "${TAILS[@]}"; do deny "$c"; allow "$c" '"agent_id":"a1"'; bgx "$c" ""; [ -z "$out" ] && ok "allow in the background: $c" || no "background tail: $c -> $out"; done
for c in "${NOTAIL[@]}"; do allow "$c"; done
allow "${TAILS[0]}" "" AGENT_WAIT_GUARD=0
echo "the refusal carries the same command in its safe form"
formof() { form="$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$out" 2>/dev/null)"; case "$form" in *"send it as it is:"*) form="${form#*send it as it is:$'\n'}" ;; *) form="" ;; esac; }
SAFE=(   # command, safe form
  'make gate > g.log 2>&1; echo "exit $?"' 'make gate > g.log 2>&1; rc=$?; echo "exit $rc"; exit $rc'
  "$(printf 'cd /x\nmake gate\n  echo EXIT:$?')" "$(printf 'cd /x\nmake gate\n  rc=$?; echo EXIT:$rc; exit $rc')"
  "make gate; printf 'rc=%s\\n' \$? >&2" "make gate; rc=\$?; printf 'rc=%s\\n' \$rc >&2; exit \$rc"
  'make gate; echo "it'"'"'s $?s, $?"; ' 'make gate; rc=$?; echo "it'"'"'s ${rc}s, $rc"; exit $rc'
  "$(printf 'python3 - <<EOF\nmake; echo $?\nEOF\necho "exit $?"')" "$(printf 'python3 - <<EOF\nmake; echo $?\nEOF\nrc=$?; echo "exit $rc"; exit $rc')"
  'make gate 2>&1 | tee g.log' 'set -o pipefail; make gate 2>&1 | tee g.log'
  'cd /x && make gate 2>&1 | tail -5' 'set -o pipefail; cd /x && make gate 2>&1 | tail -5'
  'make gate 2>&1 | tail -5; echo "exit $?"' 'set -o pipefail; make gate 2>&1 | tail -5; rc=$?; echo "exit $rc"; exit $rc'
  'cd a && make gate | tail -5' 'set -o pipefail; cd a && make gate | tail -5'
  # only reads after the echo
  'make gate > g.log 2>&1; echo "exit $?"; tail -5 g.log' 'make gate > g.log 2>&1; rc=$?; echo "exit $rc"; tail -5 g.log; exit $rc'
  "$(printf 'cd /x && make gate > g.log 2>&1\necho "exit $?"\n# the end\ngrep -E "a;b|c" g.log | head -3 2>&1;  echo done\n')" "$(printf 'cd /x && make gate > g.log 2>&1\nrc=$?; echo "exit $rc"\n# the end\ngrep -E "a;b|c" g.log | head -3 2>&1;  echo done; exit $rc')"
  'make gate 2>&1 | tee g.log; echo "exit $?"; grep FAIL g.log | head -3' 'set -o pipefail; make gate 2>&1 | tee g.log; rc=$?; echo "exit $rc"; grep FAIL g.log | head -3; exit $rc'
  'make gate > g.log; echo rc=$?; tail g.log' 'make gate > g.log; rc=$?; echo rc=$rc; tail g.log; exit $rc'
  "make gate; echo \$?; awk '{print \$1; n++}' g.log" "make gate; rc=\$?; echo \$rc; awk '{print \$1; n++}' g.log; exit \$rc"
)
for ((i = 0; i < ${#SAFE[@]}; i += 2)); do
  bgx "${SAFE[i]}" ""; formof; [ "$form" = "${SAFE[i+1]}" ] && ok "safe form: ${SAFE[i]}" || no "safe form: ${SAFE[i]} -> $form"
  bgx "$form" ""; [ -n "$form" ] && [ -z "$out" ] && ok "sent again, it passes" || no "sent again: $form -> $out"
done
GENERIC=(   # refused, no exact form: the generic text only
  'make gate | head -5' 'make gate | grep FAIL | tail -5' 'a | head -1 && make | tail -5' 'cat a | sort && make | tail -5' 'make | sed 5q'   # pipefail would fail these on success
  "$(printf 'make gate &\necho "exit $?"')" "$(printf 'make gate &&\necho "exit $?"')" 'make a; echo "a $?"; make b; echo "b $?"' 'make > g.log; tail g.log; echo "exit $?"'
  # after the echo: not only plain reads, or a place where `; exit $rc` would not run
  'make a; echo "a $?" >> a.log; make b; echo "b $?"; tail a.log' 'make a; echo "a $?"; make b; tail b.log' 'make a; echo "a $?"; tail a.log; echo "b $?"' 'make; echo "exit $?"; tail g.log && ./after' 'make; echo "exit $?"; tail g.log || true' 'make; echo "exit $?"; tail g.log &'
  'for i in a b; do make $i; echo "exit $?"; tail g.log; done' '{ make; echo "exit $?"; tail g.log; }' 'f() { make; echo "exit $?"; cat g.log; }; f' 'make; echo "exit $?"; for f in *.log; do tail $f; done' 'make; echo "exit $?"; tail $(ls -t | head -1)'
  'make; echo "exit $?"; echo "$(./after)"' 'make; echo "exit $?"; echo "$rc"' 'make; echo "exit $?"; tail g.log # the end' 'make; echo "exit $?"; tail g.log \' 'make | tee g.log; echo "$? ${PIPESTATUS[0]}"'
  "$(printf 'make; echo "exit $?"; cat <<EOF\nend\nEOF')" "$(printf 'make <<EOF; echo "exit $?"; tail g.log\nin\nEOF')"
  '(make gate; echo "exit $?")' 'make gate; echo "$rc $?"' 'make gate; echo "$(date) $?"' 'make gate; echo "$$?" $?' 'make gate; echo '"'"'$?'"'"'; echo ${?}$?'
  'make gate | tail; echo "${PIPESTATUS[0]}"' 'echo $?' 'make gate > g.log; rc=$?; echo "$rc"; ./after | sort'
)
for c in "${GENERIC[@]}"; do bgx "$c" ""; formof; grep -q '"deny"' <<<"$out" && [ -z "$form" ] && ok "generic text: $c" || no "generic text: $c -> $out"; done
pad="$(printf 'x%.0s' $(seq 1600))"
bgx "make $pad | tail -5; echo \"exit \$?\"" ""; formof
[ -z "$form" ] && [ ${#out} -lt 1500 ] && grep -qF 'start it with `set -o pipefail; ` and end it with `rc=$?; echo \"exit $rc\"; exit $rc`' <<<"$out" && ok "a long command: only the new parts" || no "long command -> $out"
bgx "make $pad; echo \"exit \$?\"; tail g.log" ""; formof
[ -z "$form" ] && grep -qF 'put `rc=$?; echo \"exit $rc\"` in place of the echo and end it with `; exit $rc`' <<<"$out" && ok "a long command with a read at the end: only the new parts" || no "long command with a read -> $out"
run 'timeout 170 tail --pid=4 -f /dev/null; make gate; echo "exit $?"'; formof
denied && [ "$form" = 'timeout 170 tail --pid=4 -f /dev/null; make gate; rc=$?; echo "exit $rc"; exit $rc' ] && ok "foreground wait that also hides its code: the form to send in the background" || no "foreground and masked -> $out"
echo "the offered form runs: same output, the real exit code"
for n in 0 3; do
  J="sh -c 'echo out; exit $n'"
  for c in "$J; echo \"exit \$?\"" "$J; printf 'rc=%s\\n' \$?" "$J | tee $T/tee.log" "$J | tail -5" "$J 2>&1 | tail -5; echo \"\$?s\"" "$(printf 'sh <<EOF\necho out; exit %s\nEOF\necho "exit $?"' "$n")" \
    "$J > $T/r.log 2>&1; echo \"exit \$?\"; tail -5 $T/r.log" "$(printf '%s > %s 2>&1\necho "exit $?"\n# look\ngrep -c nothing %s; cat %s | sort\n' "$J" "$T/r.log" "$T/r.log" "$T/r.log")"; do
    bgx "$c" ""; formof; was="$(bash -c "$c")"; got="$(bash -c "$form")"; rc=$?
    case "$c" in *'| tail'*echo*) was="${was%0s}${n}s" ;; esac   # the filter's 0 becomes the job's own code
    [ -n "$form" ] && [ "$rc" = "$n" ] && [ "$got" = "$was" ] && ok "runs, exit $n: $form" || no "runs, exit $n: $form -> ($rc) $got"
  done
done
echo "20 KB commands stay fast"
for c in 'tail a -f; ' 'echo "$? ' "echo 'a' \"b\" " '; echo $? ' ';echo "$?' ';make "$?" | tee f' 'make | tail ( ' $'\n' 'x=$( { ' '> 1> &'; do
  big="$(for _ in $(seq $((20000 / ${#c}))); do printf '%s' "$c"; done; echo .)"
  jq -nc --arg c "$big" '{tool_name:"Bash",tool_input:{command:$c}}' > "$T/fg.json"; jq -c '.tool_input.run_in_background=true' "$T/fg.json" > "$T/bg.json"
  for f in fg bg; do
    a=$(date +%s%N); python3 "$KIT/wait-guard.py" < "$T/$f.json" > /dev/null; ms=$((($(date +%s%N) - a) / 1000000))
    [ $ms -lt 1000 ] && ok "$f, 20 KB of '${c//$'\n'/\\n}': $ms ms" || no "$f, 20 KB of '$c': $ms ms"   # wide limit: a loaded box
  done
done
# shellcheck source=wait-guard-part2.sh
. "$KIT/tests/wait-guard-part2.sh"
echo "non-Bash tool, malformed input"
printf '%s' '{"tool_name":"Read","tool_input":{"command":"until grep -q x f; do sleep 1; done"}}' > "$T/in.json"
out="$(python3 "$KIT/wait-guard.py" < "$T/in.json" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "allow: non-Bash tool" || no "non-Bash -> ($rc) $out"
printf '%s' '{not json' > "$T/in.json"
out="$(python3 "$KIT/wait-guard.py" < "$T/in.json" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "allow: malformed JSON" || no "malformed -> ($rc) $out"

rm -rf "$T"
echo "wait-guard: $pass passed, $fail failed"
[ "$fail" = 0 ]
