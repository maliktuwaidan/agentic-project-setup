#!/usr/bin/env bash
# agent-context-nudge: PostToolUse on any tool in the main session (inside a long turn): one reminder per 50k step past the threshold.
# Usage: bash tests/context-nudge-tool-test.sh <kit dir>
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "${1:?kit dir}" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
N=(python3 "$KIT/context-nudge.py")
asst() { printf '{"type":"assistant","message":{"usage":{"input_tokens":1,"cache_read_input_tokens":%s,"cache_creation_input_tokens":0}}}\n' "$1"; }
for k in 120 149 150 190 200 260; do asst $((k * 1000 - 1)) > "$T/t$k.jsonl"; done   # 120k .. 260k total with the 1 input token
runt() { # runt <transcript> <session_id> [extra hook JSON] [env...]
  out="$(jq -nc --arg t "$1" --arg s "$2" --argjson x "${3:-{\}}" '{hook_event_name:"PostToolUse",tool_name:"Bash",transcript_path:$t,session_id:$s} + $x' | env AGENT_CONTEXT_NUDGE=150k AGENT_CONTEXT_BLOCK=0 XDG_STATE_HOME="$T/state" "${@:4}" "${N[@]}" 2>&1)"; rc=$?
}
silent() { [ "$rc" = 0 ] && [ -z "$out" ]; }
runt "$T/t120.jsonl" a; silent && ok "below threshold: silent" || no "below: ($rc) $out"
runt "$T/t149.jsonl" a; silent && ok "just below threshold: silent" || no "just below: $out"
runt "$T/t150.jsonl" a
jq -e '.hookSpecificOutput.hookEventName == "PostToolUse" and (.hookSpecificOutput.additionalContext | startswith("Context is 150k tokens (over 150k)") and contains("fresh agent") and contains("done") and contains("left") and contains("uncommitted"))' <<<"$out" >/dev/null \
  && [ "$(wc -l <<<"$out")" = 1 ] && ok "at threshold: one reminder line" || no "at threshold: $out"
grep -Eq '"(decision|permissionDecision)"' <<<"$out" && no "output carries a decision" || ok "never a deny/block decision"
runt "$T/t150.jsonl" a; silent && ok "second call, same step: silent" || no "same step: $out"
runt "$T/t190.jsonl" a; silent && ok "later call, still in the first step: silent" || no "step 1: $out"
runt "$T/t200.jsonl" a; grep -qF 'Context is 200k tokens' <<<"$out" && ok "+50k: reminds again" || no "+50k: $out"
runt "$T/t200.jsonl" a; silent && ok "+50k second call: silent" || no "+50k again: $out"
runt "$T/t260.jsonl" a; grep -qF 'Context is 260k tokens' <<<"$out" && ok "next step: reminds again" || no "next step: $out"
runt "$T/t260.jsonl" b; grep -qF 'Context is 260k' <<<"$out" && ok "session with no state: reminds at its step" || no "no state: $out"
runt "$T/t260.jsonl" b2 '{}' AGENT_CONTEXT_GATE=250k; grep -qF 'fresh session' <<<"$out" && ! grep -qF 'fresh agent' <<<"$out" && ok "over the dispatch gate: a fresh session, not an agent" || no "over gate: $out"
runt "$T/t200.jsonl" b3 '{}' AGENT_CONTEXT_GATE=250k; grep -qF 'fresh agent' <<<"$out" && ok "under the dispatch gate: a fresh agent" || no "under gate: $out"
runt "$T/t260.jsonl" c '{"agent_id":"sub1"}'; silent && ok "subagent (agent_id): silent" || no "agent_id: $out"
runt "$T/t260.jsonl" m '{"agent_type":"my-agent"}'; grep -qF 'Context is 260k' <<<"$out" && ok "main session run with --agent (agent_type, no agent_id): reminds" || no "agent_type main: $out"
runt "$T/t260.jsonl" k; runt "$T/t120.jsonl" k; runt "$T/t150.jsonl" k   # compaction: 260k, then under the limit, then back at it
grep -qF 'Context is 150k' <<<"$out" && ok "after a compaction: reminds again at the threshold" || no "compaction re-arm: $out"
mkdir -p "$T/state/agent-context-nudge"; : > "$T/state/agent-context-nudge/e1.step"
runt "$T/t260.jsonl" e1; grep -qF 'Context is 260k' <<<"$out" && ok "empty state file: reminds, not silent for good" || no "empty state: $out"
runt "/x/subagents/agent-1.jsonl" c; silent && ok "subagent transcript path: silent" || no "subagents path: $out"
runt "$T/t260.jsonl" d '{}' AGENT_CONTEXT_NUDGE=0; silent && ok "off (0): silent" || no "off: $out"
runt "$T/nope.jsonl" e; silent && ok "missing transcript: silent" || no "missing: $out"
out="$(echo 'not json' | "${N[@]}" 2>&1)"; rc=$?; silent && ok "garbage stdin: silent" || no "garbage: $out"
runt "$T/t260.jsonl" ""; silent && ok "no session id: silent" || no "no sid: $out"
echo "context-nudge-tool-test: $pass passed, $fail failed"
[ "$fail" = 0 ]
