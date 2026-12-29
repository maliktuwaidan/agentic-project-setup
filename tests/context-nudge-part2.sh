# shellcheck shell=bash
# Sourced by tests/context-nudge-test.sh before its summary (uses N, OLD, T, ok, no, blocked).
# A session started from this one (PostToolUse on the session-start tool): one detach line at any context size, never the reminder or a block
runst() { # runst <transcript> <tool_response JSON> [env...]
  out="$(jq -nc --arg t "$1" --argjson r "$2" '{hook_event_name:"PostToolUse",tool_name:"mcp__ccd_session__start_session",transcript_path:$t,session_id:"st",tool_response:$r}' | env "${OLD[@]}" XDG_STATE_HOME="$T/state" "${@:3}" "${N[@]}" 2>&1)"; rc=$?
}
detach() { jq -e '.hookSpecificOutput.hookEventName == "PostToolUse" and (.hookSpecificOutput.additionalContext | contains("detach_session") and (contains("Context is") | not))' <<<"$out" >/dev/null && [ "$(wc -l <<<"$out")" = 1 ]; }
S='Started session "Stand-in title" (session_id: local_00000000-1111-2222-3333-444444444444, name: stand-in). It runs on its own; you get a note here when its turn ends.'
runst "$T/d250.jsonl" "$(jq -nc --arg s "$S" '$s')"; detach && ok "started, string: one detach line" || no "started, string: ($rc) $out"
grep -qF 'own worktree' <<<"$out" && grep -qF 'use_worktree' <<<"$out" && ok "detach line: a child to detach starts in its own worktree" || no "detach line, own worktree: $out"
grep -qF "shares another session's worktree" <<<"$out" && ! grep -q 'Only a child' <<<"$out" && ok "detach line: names what the app refuses, a shared folder alone is no refusal" || no "detach line, what is refused: $out"
grep -qF 'refused: do not send it again' <<<"$out" && ok "detach line: a refused detach is not sent again" || no "detach line, refused: $out"
runst "$T/d250.jsonl" "$(jq -nc --arg s "${S/, name: stand-in/}" '[{type:"text",text:$s}]')"; detach && ok "started, block list, no name: detach line" || no "started, blocks: ($rc) $out"
runst "$T/d250.jsonl" "$(jq -nc --arg s "$S" '{content:[{type:"text",text:$s}]}')"; detach && ok "started, object: detach line" || no "started, object: ($rc) $out"
runst "$T/under.jsonl" "$(jq -nc --arg s "$S" '$s')"; detach && ok "started under 200k: detach line" || no "started under 200k: ($rc) $out"
runst "$T/giant.jsonl" "$(jq -nc --arg s "$S" '$s')"; detach && ! blocked && [ ! -e "$T/state/agent-context-nudge/st" ] && ok "started over the block limit: detach line only, no marker" || no "started at 660k: $out"
runst "$T/d250.jsonl" "$(jq -nc --arg s "$S" '$s')" AGENT_CONTEXT_NUDGE=0; [ "$rc" = 0 ] && [ -z "$out" ] && ok "started, nudge off: silent" || no "started, nudge off: $out"
for r in 'Proposed "Stand-in title" (task_id: task_72a8284b). The user sees a card and nothing runs until they start it.' \
  'The user chose "New session", the session is already opening for "Stand-in title" (task_id: task_8698fb78). Write its brief now.'; do
  runst "$T/d250.jsonl" "$(jq -nc --arg s "$r" '$s')"; [ "$rc" = 0 ] && [ -z "$out" ] && ok "not started: silent (${r:0:12})" || no "not started (${r:0:12}): $out"
done
run "$T/d250.jsonl"; a="$out"; runq "$T/d250.jsonl" q4
grep -qF 'before taking this one; a session started for the next request is detached and reports to the owner' <<<"$a" && grep -qF 'detached and reports to the owner (token-cost' <<<"$out" && ok "reminder (prompt, answer): next session detached" || no "reminder detach text: $a $out"
runst "$T/d250.jsonl" null; [ "$rc" = 0 ] && [ -z "$out" ] && ok "start tool, no result: silent" || no "start tool, no result: ($rc) $out"
