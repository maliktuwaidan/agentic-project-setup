#!/usr/bin/env bash
# agent-call-cap: PreToolUse hook that stops a subagent after AGENT_CALL_CAP tool calls (default 40); fails open.
# Usage: bash tests/call-cap-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
T="$(mktemp -d)"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
S="$T/state"; D="$S/agent-stack/agent-calls"
run() { # run <agent_id|-> [env...]; sets out, rc
  local a=""; [ "$1" != - ] && a=",\"agent_id\":\"$1\",\"agent_type\":\"lean-worker\""
  out="$(printf '{"hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{}%s}' "${TOOL:-Read}" "$a" \
    | env XDG_STATE_HOME="$S" "${@:2}" python3 "$KIT/call-cap.py" 2>&1)"; rc=$?
}
denied() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny"
  and (.permissionDecisionReason | contains("done") and contains("left") and contains("uncommitted") and contains("AGENT_CALL_CAP"))' <<<"$out" >/dev/null; }
silent() { [ "$rc" = 0 ] && [ -z "$out" ]; }
calls() { # calls <n> <agent_id> [env...]: n calls; prints how many were denied
  local i d=0; for ((i = 0; i < $1; i++)); do run "${@:2}"; denied && d=$((d + 1)); done; echo "$d"
}

run -; silent && ok "main session: silent" || no "main session: ($rc) $out"
[ -e "$D" ] && no "main session: state written" || ok "main session: no state"
[ "$(calls 40 a1)" = 0 ] && ok "subagent: 40 calls pass" || no "subagent: a call under the cap was denied"
run a1; denied && ok "subagent: call 41 denied with done/left" || no "call 41: ($rc) $out"
grep -qF '40 tool calls' <<<"$out" && ok "reason names the cap" || no "reason: $out"
run a1; denied && ok "subagent: call 42 still denied" || no "call 42: ($rc) $out"
grep -qF 'SubagentHandback' <<<"$out" && ok "reason names the hand-back call" || no "reason has no hand-back: $out"
# the report call: an agent at the cap must still be able to deliver its report (5 agents lost theirs to 15 refusals)
n="$(stat -c %s "$D/a1")"
TOOL=SubagentHandback run a1; silent && ok "hand-back call past the cap: allowed" || no "hand-back refused: ($rc) $out"
[ "$(stat -c %s "$D/a1")" = "$n" ] && ok "hand-back call: not counted" || no "hand-back counted"
run a1; denied && ok "any other call after it: still denied" || no "call after hand-back: ($rc) $out"
TOOL=mcp__x__SubagentHandback run a1; denied && ok "a tool that only contains the name: denied" || no "look-alike tool passed: ($rc) $out"
TOOL=SubagentHandback run h1; silent && [ ! -e "$D/h1" ] && ok "hand-back as the first call: allowed, no state" || no "first-call hand-back: ($rc) $out"
run a2; silent && ok "other agent: own count" || no "other agent: ($rc) $out"
[ "$(calls 6 a3 AGENT_CALL_CAP=5)" = 1 ] && ok "AGENT_CALL_CAP=5: call 6 denied" || no "cap 5"
run a3 AGENT_CALL_CAP=5; grep -qF '5 tool calls' <<<"$out" && ok "reason names the set cap" || no "set cap reason: $out"
[ "$(calls 3 a4 AGENT_CALL_CAP=0)" = 0 ] && [ ! -e "$D/a4" ] && ok "AGENT_CALL_CAP=0: off, nothing counted" || no "cap 0"
[ "$(calls 41 a5 AGENT_CALL_CAP=abc)" = 1 ] && ok "bad cap value: default 40 kept" || no "bad cap value"
# warning 10 calls before the cap: allowed, one context line, no decision
warned() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and (has("permissionDecision") | not)
  and (.additionalContext | contains("10 left") and contains("SubagentHandback"))' <<<"$out" >/dev/null; }
run w1 AGENT_CALL_CAP=12; silent && ok "cap 12: call 1 silent" || no "cap 12 call 1: ($rc) $out"
TOOL=SubagentHandback run w1 AGENT_CALL_CAP=12; silent && ok "hand-back at the warning count: silent, not counted" || no "hand-back at warn: ($rc) $out"
run w1 AGENT_CALL_CAP=12; warned && ok "cap 12: call 2 warns, no decision" || no "cap 12 call 2: ($rc) $out"
grep -qF '2 of 12' <<<"$out" && ok "warning names the count and the cap" || no "warning text: $out"
run w1 AGENT_CALL_CAP=12; silent && ok "cap 12: call 3 silent" || no "cap 12 call 3: ($rc) $out"
[ "$(calls 9 w1 AGENT_CALL_CAP=12)" = 0 ] && ok "cap 12: calls 4-12 pass" || no "cap 12: a call under the cap was denied"
run w1 AGENT_CALL_CAP=12; denied && ok "cap 12: call 13 denied" || no "cap 12 call 13: ($rc) $out"
w=0; for ((i = 0; i < 11; i++)); do run w2 AGENT_CALL_CAP=10; [ -n "$out" ] && ! denied && w=$((w + 1)); done
[ "$w" = 0 ] && denied && ok "cap 10: no warning, call 11 denied" || no "cap 10: $w warnings, last ($rc) $out"
# fails open
rm -f "$D/a1"; run a1; silent && ok "state file gone: allowed, count starts again" || no "state gone: ($rc) $out"
: > "$T/file"; run b1 XDG_STATE_HOME="$T/file"; silent && ok "state dir unusable: allowed" || no "unusable dir: ($rc) $out"
run "../../escape"; silent && ok "unsafe agent_id: allowed" || no "unsafe id: ($rc) $out"
[ -e "$S/escape" ] || [ -e "$T/escape" ] && no "unsafe agent_id: wrote outside the state dir" || ok "unsafe agent_id: nothing written outside"
out="$(echo 'not json' | XDG_STATE_HOME="$S" python3 "$KIT/call-cap.py" 2>&1)"; rc=$?; silent && ok "garbage stdin: silent" || no "garbage: ($rc) $out"
out="$(XDG_STATE_HOME="$S" python3 "$KIT/call-cap.py" </dev/null 2>&1)"; rc=$?; silent && ok "empty stdin: silent" || no "empty: ($rc) $out"
# parallel calls in one message: each counts once, no lost update
for i in $(seq 45); do run p1 & done >/dev/null; wait
[ "$(stat -c %s "$D/p1")" = 45 ] && ok "45 parallel calls: counted 45" || no "parallel: counted $(stat -c %s "$D/p1" 2>/dev/null)"
# old counters are pruned when a new agent starts
: > "$D/old"; touch -d '8 days ago' "$D/old"; run n1
[ -e "$D/old" ] && no "old counter kept" || ok "counter older than 7 days pruned"
echo "call-cap-test: $pass passed, $fail failed"
rm -rf "$T"
[ "$fail" = 0 ]
