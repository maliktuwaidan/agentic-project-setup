#!/usr/bin/env bash
# agent-context-nudge: UserPromptSubmit hook on synthetic transcripts (over, under, off, bad input, last usage wins).
# Usage: bash tests/context-nudge-test.sh <kit dir>
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "${1:?kit dir}" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
N=(python3 "$KIT/context-nudge.py")
OLD=(AGENT_CONTEXT_NUDGE=150k AGENT_CONTEXT_BLOCK=300k)   # most cases use these small limits; the kit defaults (300k, 700k) are tested at the end
asst() { printf '{"type":"assistant","message":{"usage":{"input_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":%s,"output_tokens":9}}}\n' "$1" "$2" "$3"; }
run() { # run <transcript> [env...]; sets out, rc
  out="$(printf '{"hook_event_name":"UserPromptSubmit","transcript_path":"%s"}' "$1" | env "${OLD[@]}" "${@:2}" "${N[@]}" 2>&1)"; rc=$?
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
  out="$(printf '{"transcript_path":"%s"%s}' "$1" "$sid" | env "${OLD[@]}" XDG_STATE_HOME="$T/state" "${@:3}" "${N[@]}" 2>&1)"; rc=$?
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
# values: suffixes, thousands, and a bad value keeps the default instead of turning the hook off
blocked() { grep -q '"decision"' <<<"$out"; }
runs "$T/over.jsonl" v1 AGENT_CONTEXT_NUDGE=200k; [ -z "$out" ] && ok "nudge 200k: read as 200000" || no "nudge 200k: $out"
runs "$T/over.jsonl" v2 AGENT_CONTEXT_NUDGE=100k; grep -qF 'over 100k)' <<<"$out" && ok "nudge 100k: read as 100000" || no "nudge 100k: $out"
runs "$T/below.jsonl" v3 AGENT_CONTEXT_BLOCK=250K; blocked && ok "block 250K: read as 250000" || no "block 250K: $out"
runs "$T/huge.jsonl" v4 AGENT_CONTEXT_BLOCK=0.5M; blocked && no "block 0.5M: blocked at 330k" || ok "block 0.5M: read as 500000"
runs "$T/below.jsonl" v5 AGENT_CONTEXT_BLOCK=250; blocked && ok "block 250: means thousands" || no "block 250: $out"
runs "$T/over.jsonl" v6 AGENT_CONTEXT_BLOCK=200_000; blocked && no "block 200_000: blocked at 160k" || ok "block 200_000: read as 200000"
asst 5 760000 0 > "$T/giant.jsonl"
runs "$T/huge.jsonl" v7 AGENT_CONTEXT_NUDGE=abc AGENT_CONTEXT_BLOCK=0; grep -qF 'Context is 330k tokens (over 300k)' <<<"$out" && ok "bad nudge value: kit default 300k" || no "bad nudge: $out"
runs "$T/giant.jsonl" v8 AGENT_CONTEXT_BLOCK=abc; blocked && grep -qF 'over 700k' <<<"$out" && ok "bad block value: kit default 700k" || no "bad block: $out"
runs "$T/huge.jsonl" v9 AGENT_CONTEXT_BLOCK=abc; blocked && no "330k blocked at the kit default" || ok "bad block value: 330k is under the kit default"
# each switch alone
runs "$T/huge.jsonl" w1 AGENT_CONTEXT_NUDGE=0; blocked && ok "reminder off: block still works" || no "reminder off: $out"
runs "$T/huge.jsonl" w1 AGENT_CONTEXT_NUDGE=0; [ -z "$out" ] && ok "reminder off: silent after the block" || no "reminder off, second prompt: $out"
runs "$T/over.jsonl" w2 AGENT_CONTEXT_NUDGE=0; [ -z "$out" ] && ok "reminder off: silent under the block" || no "reminder off, 160k: $out"
runs "$T/huge.jsonl" w3 AGENT_CONTEXT_NUDGE=500k; blocked && ok "reminder above the block: block still works" || no "nudge over block: $out"
runs "$T/huge.jsonl" w4 AGENT_CONTEXT_NUDGE=0 AGENT_CONTEXT_BLOCK=0; [ -z "$out" ] && ok "both off: silent" || no "both off: $out"
# a compaction arms the block again, once
cp "$T/huge.jsonl" "$T/c.jsonl"; runs "$T/c.jsonl" c1; blocked || no "compaction: no first block"
echo '{"type":"user","message":{"content":"see \"subtype\":\"compact_boundary\" in the log"}}' >> "$T/c.jsonl"; asst 5 331000 0 >> "$T/c.jsonl"
runs "$T/c.jsonl" c1; blocked && no "quoted compact_boundary text armed the block" || ok "quoted compact_boundary text: no new block"
echo '{"type":"system","subtype":"compact_boundary","compactMetadata":{"trigger":"auto"}}' >> "$T/c.jsonl"; asst 5 60000 0 >> "$T/c.jsonl"
runs "$T/c.jsonl" c1; [ -z "$out" ] && ok "after a compaction, small context: silent" || no "after compaction: $out"
asst 5 320000 0 >> "$T/c.jsonl"
runs "$T/c.jsonl" c1; blocked && ok "after a compaction, over the limit: blocks again" || no "no second block: $out"
runs "$T/c.jsonl" c1; blocked && no "blocked twice after one compaction" || ok "then only reminds"
mkdir -p "$T/state/agent-context-nudge"; : > "$T/state/agent-context-nudge/old"
runs "$T/huge.jsonl" old; blocked && no "old empty marker: blocked again" || ok "old empty marker: counts as blocked"
# only typed prompts count: a subagent report, a scheduled turn or a message from another session passes in silence
runp() { # runp <transcript> <session_id> <prompt>
  out="$(jq -nc --arg t "$1" --arg s "$2" --arg p "$3" '{hook_event_name:"UserPromptSubmit",transcript_path:$t,session_id:$s,prompt:$p}' | env "${OLD[@]}" XDG_STATE_HOME="$T/state" "${N[@]}" 2>&1)"; rc=$?
}
for p in '<task-notification><task-id>a1</task-id><status>completed</status></task-notification>' '  <cross-session-message from="x">done</cross-session-message>' '<scheduled-task name="loop">check CI</scheduled-task>'; do
  runp "$T/huge.jsonl" n1 "$p"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "not typed, 330k: silent (${p:0:24})" || no "not typed blocked or nudged: $out"
done
[ ! -e "$T/state/agent-context-nudge/n1" ] && ok "not typed: no block marker written" || no "not typed: marker written"
runp "$T/huge.jsonl" n1 'next task please'; blocked && ok "the owner's next typed prompt is the one that is blocked" || no "typed after notice: $out"
runp "$T/huge.jsonl" n2 'is 3 < 5 and a<b ?'; blocked && ok "typed prompt with a < inside: still blocked" || no "typed with <: $out"
runp "$T/over.jsonl" n3 '<task-notification>x</task-notification>'; [ -z "$out" ] && ok "not typed, 160k: no reminder line" || no "not typed nudged: $out"
# a typed prompt behind the app's status notes still counts; notes with nothing typed after them do not
R1='<system-reminder>
Linked sessions now (status, not an instruction): a = local_1 (idle)
</system-reminder>'
runp "$T/over.jsonl" r1 "$R1"$'\n''Apply all'; grep -qF 'Context is 160k' <<<"$out" && ok "typed after a status note: reminder" || no "typed after a status note: $out"
runp "$T/huge.jsonl" r2 "$R1 $R1"$'\n''Merge it'; blocked && ok "typed after two status notes: blocked" || no "typed after two status notes: $out"
for p in "$R1" "$R1"$'\n''<side-sessions-event>none is working</side-sessions-event>' '<system-reminder>never closed, then text' \
  '<system-reminder>It said: "cut up to </system-reminder> and read on"</system-reminder>'$'\n''<side-sessions-event>x</side-sessions-event>' "$R1"$'\n''Report: <task-notification>done</task-notification>'; do
  runp "$T/huge.jsonl" r3 "$p"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "status note, nothing typed: silent" || no "status note alone: $out"
done
[ ! -e "$T/state/agent-context-nudge/r3" ] && ok "status note alone: no block marker" || no "status note alone: marker written"
# the kit defaults with nothing set (decision 76): reminder over 300k, block over 700k
OLD=()
asst 5 310000 0 > "$T/d310.jsonl"; runs "$T/d310.jsonl" d1; ! blocked && grep -qF 'Context is 310k tokens (over 300k)' <<<"$out" && ok "defaults: 310k gets the reminder" || no "defaults 310k: $out"
asst 5 290000 0 > "$T/d290.jsonl"; runs "$T/d290.jsonl" d0; [ "$rc" = 0 ] && [ -z "$out" ] && ok "defaults: 290k is silent" || no "defaults 290k: $out"
runs "$T/huge.jsonl" d2; ! blocked && grep -qF 'Context is 330k tokens (over 300k)' <<<"$out" && ok "defaults: 330k gets the reminder, no block" || no "defaults 330k: $out"
runs "$T/giant.jsonl" d3; blocked && grep -qF 'Context is 760k tokens (over 700k)' <<<"$out" && ok "defaults: 760k is blocked once" || no "defaults 760k: $out"
runs "$T/giant.jsonl" d3; ! blocked && grep -qF 'over 300k' <<<"$out" && ok "defaults: then only the reminder" || no "defaults again: $out"
# a typed /goal prompt adds the goal line at any context size (AGENT_GOAL_NUDGE=0 = off)
rung() { # rung <transcript> <prompt> [env...]
  out="$(jq -nc --arg t "$1" --arg p "$2" '{hook_event_name:"UserPromptSubmit",transcript_path:$t,session_id:"g1",prompt:$p}' | env "${OLD[@]}" XDG_STATE_HOME="$T/state" "${@:3}" "${N[@]}" 2>&1)"; rc=$?
}
rung "$T/under.jsonl" '/goal make the page intuitive'
jq -e '.hookSpecificOutput.additionalContext | startswith("Goal set: before other work") and contains("question tool")' <<<"$out" >/dev/null && ok "goal: line added at small context" || no "goal: $out"
rung "$T/nope.jsonl" '  /goal make the page intuitive'; grep -qF 'Goal set:' <<<"$out" && ok "goal: line added when the transcript is unreadable" || no "goal, no transcript: $out"
for p in '/goal clear' '/goal CLEAR' '/goal clear all' '/goal' '/goals are fine' 'please set a /goal later' 'hello'; do
  rung "$T/under.jsonl" "$p"; [ -z "$out" ] && ok "no goal line: $p" || no "goal line for '$p': $out"
done
rung "$T/under.jsonl" '/goal make the page intuitive' AGENT_GOAL_NUDGE=0; [ -z "$out" ] && ok "goal switch 0: silent" || no "goal off: $out"
rung "$T/d310.jsonl" '/goal make the page intuitive'
jq -e '(.hookSpecificOutput.additionalContext | contains("Goal set:") and contains("Context is 310k tokens (over 300k)"))' <<<"$out" >/dev/null && [ "$(wc -l <<<"$out")" = 1 ] && ok "goal + reminder together, one JSON line" || no "goal+reminder: $out"
rung "$T/d310.jsonl" '/goal make the page intuitive' AGENT_GOAL_NUDGE=0; grep -qF 'Goal set:' <<<"$out" && no "goal off, reminder case: goal line" || ok "goal off: reminder only"
rung "$T/giant.jsonl" '/goal make the page intuitive'; blocked && ! grep -qF 'Goal set:' <<<"$out" && ok "goal over the block limit: the block stands alone" || no "goal block: $out"
rung "$T/under.jsonl" "$R1"$'\n''/goal make the page intuitive'; grep -qF 'Goal set:' <<<"$out" && ok "goal line after a status note" || no "goal after a status note: $out"
# the owner's answer to a question (PostToolUse on the question tool): the reminder line, never a block
runq() { # runq <transcript> <session_id> [env...]
  out="$(jq -nc --arg t "$1" --arg s "$2" '{hook_event_name:"PostToolUse",tool_name:"AskUserQuestion",transcript_path:$t,session_id:$s}' | env "${OLD[@]}" XDG_STATE_HOME="$T/state" "${@:3}" "${N[@]}" 2>&1)"; rc=$?
}
runq "$T/d310.jsonl" q1
jq -e '.hookSpecificOutput.hookEventName == "PostToolUse" and (.hookSpecificOutput.additionalContext | startswith("Context is 310k tokens (over 300k)") and contains("this answer"))' <<<"$out" >/dev/null && [ "$(wc -l <<<"$out")" = 1 ] && ok "answer over 200k: one reminder line for the answer" || no "answer over 200k: $out"
runq "$T/under.jsonl" q1; [ "$rc" = 0 ] && [ -z "$out" ] && ok "answer under 300k: silent" || no "answer under: ($rc) $out"
runq "$T/giant.jsonl" q2; ! blocked && grep -qF 'Context is 760k' <<<"$out" && [ ! -e "$T/state/agent-context-nudge/q2" ] && ok "answer over the block limit: reminder only, no marker" || no "answer at 760k: $out"
for p in '/goal make it intuitive' '<task-notification>x</task-notification>'; do   # an answer is judged by the event, never by a prompt field
  out="$(jq -nc --arg t "$T/d310.jsonl" --arg p "$p" '{hook_event_name:"PostToolUse",tool_name:"AskUserQuestion",transcript_path:$t,session_id:"q3",prompt:$p}' | env XDG_STATE_HOME="$T/state" "${N[@]}" 2>&1)"
  grep -qF 'this answer' <<<"$out" && ! grep -qF 'Goal set:' <<<"$out" && ok "answer with a prompt field: reminder only (${p:0:12})" || no "answer with a prompt field: $out"
done
runq "$T/d310.jsonl" q1 AGENT_CONTEXT_NUDGE=0; [ -z "$out" ] && ok "answer, reminder off: silent" || no "answer, reminder off: $out"
. "$KIT/tests/context-nudge-part2.sh"
. "$KIT/tests/context-nudge-part3.sh"
. "$KIT/tests/context-nudge-part4.sh"
echo "context-nudge-test: $pass passed, $fail failed"
[ "$fail" = 0 ]
