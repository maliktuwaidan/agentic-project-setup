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
