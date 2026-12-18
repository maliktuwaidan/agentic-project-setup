#!/usr/bin/env bash
# agent-context-nudge: UserPromptSubmit hook on synthetic transcripts (over, under, off, bad input, last usage wins).
# Usage: bash tests/context-nudge-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:?kit dir}" && pwd)"
T=/tmp/context-nudge-test
rm -rf "$T"; mkdir -p "$T"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
N=(python3 "$KIT/context-nudge.py")
asst() { printf '{"type":"assistant","message":{"usage":{"input_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":%s,"output_tokens":9}}}\n' "$1" "$2" "$3"; }
run() { # run <transcript> [env...]; sets out, rc
  out="$(printf '{"hook_event_name":"UserPromptSubmit","transcript_path":"%s"}' "$1" | env "${@:2}" "${N[@]}" 2>&1)"; rc=$?
}
{ echo '{"type":"user"}'; asst 10 120000 40000; } > "$T/over.jsonl"
run "$T/over.jsonl"
[ "$rc" = 0 ] && ok "over: exit 0" || no "over: exit $rc"
jq -e '.hookSpecificOutput.hookEventName == "UserPromptSubmit" and (.hookSpecificOutput.additionalContext | startswith("Context is 160k tokens (over 150k)")) and (.hookSpecificOutput.additionalContext | contains("token-cost section 1"))' <<<"$out" >/dev/null \
  && ok "over: one valid JSON object" || no "over: JSON ($out)"
[ "$(wc -l <<<"$out")" = 1 ] && ok "over: one line" || no "over: lines"
asst 5 100000 40000 > "$T/under.jsonl"
run "$T/under.jsonl"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "under: silent" || no "under: ($rc) $out"
run "$T/over.jsonl" AGENT_CONTEXT_NUDGE=0; [ "$rc" = 0 ] && [ -z "$out" ] && ok "off (0): silent" || no "off: ($rc) $out"
run "$T/over.jsonl" AGENT_CONTEXT_NUDGE=200000; [ "$rc" = 0 ] && [ -z "$out" ] && ok "env threshold raised: silent" || no "env raised: $out"
run "$T/over.jsonl" AGENT_CONTEXT_NUDGE=100000
grep -qF 'over 100k)' <<<"$out" && ok "env threshold lowered: text uses it" || no "env lowered: $out"
run "$T/nope.jsonl"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "missing transcript: silent" || no "missing: ($rc) $out"
out="$(echo 'not json' | "${N[@]}" 2>&1)"; rc=$?; [ "$rc" = 0 ] && [ -z "$out" ] && ok "garbage stdin: silent" || no "garbage: ($rc) $out"
out="$("${N[@]}" </dev/null 2>&1)"; rc=$?; [ "$rc" = 0 ] && [ -z "$out" ] && ok "empty stdin: silent" || no "empty: ($rc) $out"
run "$T/over.jsonl" AGENT_CONTEXT_NUDGE=abc; [ "$rc" = 0 ] && ok "bad env: exit 0, no traceback" || no "bad env: $rc"
grep -q Traceback <<<"$out" && no "bad env: traceback" || ok "bad env: no traceback"
{ asst 1 10000 0; asst 1 190000 0; echo '{"type":"assistant","message":{"content":"x"}}'; echo '{"type":"user"}'; echo 'half a li'; } > "$T/last.jsonl"
run "$T/last.jsonl"; grep -qF 'Context is 190k' <<<"$out" && ok "usage-less last line: earlier assistant usage used" || no "last usage: $out"
{ asst 1 190000 0; asst 1 20000 0; } > "$T/shrunk.jsonl"
run "$T/shrunk.jsonl"; [ -z "$out" ] && ok "last usage wins (after /compact): silent" || no "shrunk: $out"
{ echo '{"type":"assistant","message":{"usage":{"input_tokens":1,"cache_read_input_tokens":190000}}}'; python3 -c 'print(("x" * 2000 + "\n") * 300, end="")'; } > "$T/big.jsonl"
run "$T/big.jsonl"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "usage older than 256 KB tail: silent" || no "big: ($rc) $out"
runs() { # runs <transcript> <session_id|-> [env...]: like run, with a session id and a fake state dir
  local sid=""; [ "$2" != - ] && sid=",\"session_id\":\"$2\""
  out="$(printf '{"transcript_path":"%s"%s}' "$1" "$sid" | env XDG_STATE_HOME="$T/state" "${@:3}" "${N[@]}" 2>&1)"; rc=$?
}
asst 5 330000 0 > "$T/huge.jsonl"
runs "$T/huge.jsonl" s1
jq -e '.decision == "block" and (.reason | contains("330k")) and (.reason | contains("300k"))' <<<"$out" >/dev/null && ok "block: first prompt over 300k" || no "block: ($rc) $out"
[ -e "$T/state/agent-context-nudge/s1" ] && ok "block: session marker written" || no "block: no marker"
runs "$T/huge.jsonl" s1
jq -e '.hookSpecificOutput.additionalContext | startswith("Context is 330k")' <<<"$out" >/dev/null && ok "block: same session next prompt only reminds" || no "block twice: $out"
runs "$T/huge.jsonl" s2 AGENT_CONTEXT_BLOCK=0
grep -q '"decision"' <<<"$out" && no "block off: blocked" || ok "block off (0): no block"
grep -qF 'Context is 330k' <<<"$out" && ok "block off (0): reminder" || no "block off: $out"
runs "$T/over.jsonl" s3
grep -q '"decision"' <<<"$out" && no "150-300k: blocked" || ok "150-300k: no block"
grep -qF 'Context is 160k' <<<"$out" && ok "150-300k: reminder" || no "150-300k: $out"
asst 5 290000 0 > "$T/below.jsonl"; runs "$T/below.jsonl" s4
grep -q '"decision"' <<<"$out" && no "290k: blocked" || ok "290k: no block (limit 300k)"
runs "$T/huge.jsonl" -
grep -q '"decision"' <<<"$out" && no "no session_id: blocked" || ok "no session_id: no block"
grep -qF 'Context is 330k' <<<"$out" && ok "no session_id: reminder" || no "no session_id: $out"
echo "context-nudge-test: $pass passed, $fail failed"
[ "$fail" = 0 ]
