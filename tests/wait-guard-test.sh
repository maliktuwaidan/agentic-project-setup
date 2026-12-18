#!/usr/bin/env bash
# agent-wait-guard: PreToolUse Bash hook that denies a polling wait loop in the main session; a subagent may wait.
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
[ -z "$(bg 'for i in $(seq 1 28); do gh pr checks 1 && break; sleep 20; done')" ] && [ -z "$(bg 'sleep 150; gh run view 1')" ] && ok "allow: a wait in the background" || no "background wait denied"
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
