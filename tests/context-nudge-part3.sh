# shellcheck shell=bash
# Sourced by tests/context-nudge-test.sh after part2 (uses N, T, ok, no, asst, runp, runst, detach, S).
# 1. PreToolUse context gate: over AGENT_CONTEXT_GATE (default 350k) the main session's Agent, Workflow and ship tail are refused
asst 5 349000 0 > "$T/g349.jsonl"; asst 5 351000 0 > "$T/g351.jsonl"
rpre() { # rpre <transcript> <tool_name> <tool_input JSON> [extra hook JSON] [env...]
  out="$(jq -nc --arg t "$1" --arg n "$2" --argjson i "$3" --argjson x "${4:-{\}}" '{hook_event_name:"PreToolUse",tool_name:$n,tool_input:$i,transcript_path:$t,session_id:"g",cwd:"/"} + $x' | env XDG_STATE_HOME="$T/state" "${@:5}" "${N[@]}" 2>&1)"; rc=$?
}
denied() { jq -e '.hookSpecificOutput.hookEventName == "PreToolUse" and .hookSpecificOutput.permissionDecision == "deny" and (.hookSpecificOutput.permissionDecisionReason | contains("351k") and contains("350k") and contains("fresh session") and contains("plan or state file"))' <<<"$out" >/dev/null && [ "$rc" = 0 ]; }
quiet() { [ "$rc" = 0 ] && [ -z "$out" ]; }
LAND='{"command":"agent-forge pr land 12"}'
rpre "$T/g351.jsonl" Agent '{"prompt":"x"}'; denied && ok "gate: Agent over 350k refused, names the hand-off" || no "gate Agent: ($rc) $out"
rpre "$T/g351.jsonl" Workflow '{"script":"x"}'; denied && ok "gate: Workflow over 350k refused" || no "gate Workflow: $out"
rpre "$T/g351.jsonl" Bash "$LAND"; denied && ok "gate: ship tail over 350k refused" || no "gate land: $out"
rpre "$T/g351.jsonl" Bash '{"command":"cd /x && rtk agent-forge  pr land 7 --wait"}'; denied && ok "gate: ship tail inside a chain refused" || no "gate land chain: $out"
rpre "$T/g351.jsonl" Bash '{"command":"agent-auto ship shop 7"}'; denied && ok "gate: auto ship refused" || no "gate auto ship: $out"
rpre "$T/g351.jsonl" Bash '{"command":"agent-forge pr checks 12; git status"}'; quiet && ok "gate: other Bash passes" || no "gate other Bash: $out"
rpre "$T/g351.jsonl" Bash '{"command":"grep -rn \"agent-forge pr land\" docs/; echo agent-forge pr land"}'; quiet && ok "gate: a command that only mentions the ship tail passes" || no "gate mention: $out"
rpre "$T/g351.jsonl" Bash '{"command":"git push\nagent-forge pr land 3"}'; denied && ok "gate: ship tail on its own line refused" || no "gate newline land: $out"
rpre "$T/g349.jsonl" Agent '{"prompt":"x"}'; quiet && ok "gate: Agent under 350k passes" || no "gate under: $out"
rpre "$T/g351.jsonl" Agent '{"prompt":"x"}' '{"agent_id":"a1"}'; quiet && ok "gate: subagent passes" || no "gate subagent: $out"
rpre "/x/subagents/agent-1.jsonl" Agent '{"prompt":"x"}'; quiet && ok "gate: subagent transcript passes" || no "gate subagents path: $out"
rpre "$T/g351.jsonl" Agent '{"prompt":"x"}' '{}' AGENT_CONTEXT_GATE=0; quiet && ok "gate off (0): passes" || no "gate off: $out"
rpre "$T/g351.jsonl" Agent '{"prompt":"x"}' '{}' AGENT_CONTEXT_GATE=400k; quiet && ok "gate raised to 400k: passes" || no "gate 400k: $out"
rpre "$T/g351.jsonl" Agent '{"prompt":"x"}' '{}' AGENT_CONTEXT_NUDGE=0 AGENT_CONTEXT_BLOCK=0; denied && ok "gate works with reminder and block off" || no "gate alone: $out"
# An independent review still runs over the limit (token-cost section 4): a reviewer agent type, or a description that starts with "Review"
for a in '{"subagent_type":"pr-reviewer"}' '{"subagent_type":"superpowers:code-reviewer"}' '{"subagent_type":"differential-review:adversarial-modeler"}' \
  '{"subagent_type":"general-purpose","description":"Review task 3 diff"}' '{"description":"review the fix round"}' \
  '{"subagent_type":"general-purpose","description":"Re-review Task 2 fix round 1"}' '{"description":"Code review task 3"}' \
  '{"description":"Spec review"}' '{"description":"Security review of PR 12"}'; do
  rpre "$T/g351.jsonl" Agent "$(jq -c '. + {prompt:"x"}' <<<"$a")"; quiet && ok "gate: review passes ($a)" || no "gate review $a: $out"
done
for a in '{"subagent_type":"general-purpose","description":"Address review findings"}' '{"subagent_type":"preview-builder"}' \
  '{"subagent_type":"fork","description":"Review the diff"}' '{"subagent_type":"Fork","description":"Review the diff"}' \
  '{"subagent_type":"general-purpose","description":"Preview page"}' '{"description":"Fix review findings"}'; do
  rpre "$T/g351.jsonl" Agent "$(jq -c '. + {prompt:"x"}' <<<"$a")"; denied && ok "gate: not a review, refused ($a)" || no "gate non-review $a: $out"
done
rpre "$T/g351.jsonl" Agent '["x"]'; denied && ok "gate: a tool_input that is not an object is refused" || no "gate non-object input: ($rc) $out"
rpre "$T/g351.jsonl" Agent '{"prompt":"x"}'; jq -e '.hookSpecificOutput.permissionDecisionReason | contains("review") and contains("subagent_type")' <<<"$out" >/dev/null && ok "gate: refusal names the review path" || no "gate review path: $out"
for t in mcp__ccd_session__hand_off_to_session mcp__ccd_turn__wrap_up AskUserQuestion Read; do
  rpre "$T/g351.jsonl" "$t" '{}'; quiet && ok "gate: $t passes" || no "gate $t: $out"
done
rpre "$T/nope.jsonl" Agent '{"prompt":"x"}'; quiet && ok "gate: missing transcript passes" || no "gate missing: $out"
# 3. PreToolUse on ExitPlanMode: over AGENT_CONTEXT_PLAN (default 300k) refused once per session unless a question offered a fresh session
quest() { jq -nc --arg l "$1" --arg d "$2" '{type:"assistant",message:{content:[{type:"text",text:"x"},{type:"tool_use",name:"AskUserQuestion",input:{questions:[{question:"Where to build?",options:[{label:"Build here",description:"y"},{label:$l,description:$d}]}]}}]}}'; }
PB='{"type":"system","subtype":"compact_boundary"}'
asst 5 300000 0 > "$T/p300.jsonl"; asst 5 354000 0 > "$T/p354.jsonl"; asst 5 299000 0 > "$T/p299.jsonl"
{ quest 'Fresh session (recommended)' 'reads only the plan path'; cat "$T/p354.jsonl"; } > "$T/pasked.jsonl"
{ quest 'Start over' 'a new session reads only the plan path'; cat "$T/p354.jsonl"; } > "$T/pdesc.jsonl"
{ quest 'Blue' 'a fresh look'; cat "$T/p354.jsonl"; } > "$T/pother.jsonl"
{ quest 'Fresh session' 'x'; echo "$PB"; cat "$T/p354.jsonl"; } > "$T/pcomp.jsonl"
{ echo "$PB"; quest 'Fresh session' 'x'; cat "$T/p354.jsonl"; } > "$T/pcomp2.jsonl"
{ jq -nc '{type:"user",message:{content:"AskUserQuestion: Fresh session"}}'; echo '{"AskUserQuestion'; cat "$T/p354.jsonl"; } > "$T/pquote.jsonl"
rplan() { rpre "$1" ExitPlanMode '{"plan":"x"}' "{\"session_id\":\"$2\"}" "${@:3}"; }
pdenied() { jq -e --arg k "$1" '.hookSpecificOutput.permissionDecision == "deny" and (.hookSpecificOutput.permissionDecisionReason | contains($k) and contains("over 300k") and contains("65M tokens") and contains("Fresh session on the plan path (recommended)") and contains("ExitPlanMode again"))' <<<"$out" >/dev/null && [ "$rc" = 0 ]; }
rplan "$T/p299.jsonl" pa; quiet && ok "plan: under 300k passes" || no "plan under: $out"
rplan "$T/p354.jsonl" pa; pdenied 354k && ok "plan: over 300k refused, names size, price and question" || no "plan over: ($rc) $out"
rplan "$T/p354.jsonl" pa; quiet && ok "plan: second call passes" || no "plan second: $out"
rplan "$T/p300.jsonl" pb; pdenied 300k && ok "plan: another session is refused on its own" || no "plan other session: $out"
rplan "$T/pasked.jsonl" pc; quiet && ok "plan: fresh session already offered (label) passes" || no "plan asked: $out"
rplan "$T/pdesc.jsonl" pd; quiet && ok "plan: new session already offered (description) passes" || no "plan asked, description: $out"
rplan "$T/pother.jsonl" pe; pdenied 354k && ok "plan: an unrelated question does not count" || no "plan other question: $out"
rplan "$T/pcomp.jsonl" pf; pdenied 354k && ok "plan: an offer before a compaction does not count" || no "plan offer before compaction: $out"
rplan "$T/pcomp2.jsonl" pg; quiet && ok "plan: an offer after a compaction counts" || no "plan offer after compaction: $out"
rplan "$T/pquote.jsonl" ph; pdenied 354k && ok "plan: text that only names the tool, or a cut line, does not count" || no "plan quote: $out"
rplan "$T/p354.jsonl" pi AGENT_CONTEXT_PLAN=0; quiet && ok "plan: switch off (0) passes" || no "plan off: $out"
rplan "$T/p354.jsonl" pi AGENT_CONTEXT_PLAN=400k; quiet && ok "plan: limit raised to 400k passes" || no "plan 400k: $out"
rplan "$T/p354.jsonl" pi AGENT_CONTEXT_GATE=0 AGENT_CONTEXT_NUDGE=0 AGENT_CONTEXT_BLOCK=0; pdenied 354k && ok "plan: works with the other switches off" || no "plan alone: $out"
rpre "$T/p354.jsonl" ExitPlanMode '{}' '{"session_id":"pj","agent_id":"a1"}'; quiet && ok "plan: subagent passes" || no "plan subagent: $out"
mkdir -p "$T/subagents"; cp "$T/p354.jsonl" "$T/subagents/a.jsonl"; rplan "$T/subagents/a.jsonl" pj; quiet && ok "plan: subagent transcript passes" || no "plan subagents path: $out"
rplan "$T/nope.jsonl" pk; quiet && ok "plan: unreadable transcript passes" || no "plan missing: $out"
rplan "$T/p354.jsonl" ""; quiet && ok "plan: no session id passes" || no "plan no sid: $out"
rplan "$T/p354.jsonl" pl XDG_STATE_HOME=/dev/null; quiet && ok "plan: unusable state dir passes (else it would refuse every time)" || no "plan no state: $out"
# 4. PreToolUse on the session-start tool: lists the repo's other worktrees (branch, last commit subject); never refuses
G=(git -c user.name=t -c user.email=t@t -c init.defaultBranch=main)
mkdir -p "$T/repo" "$T/plain" && "${G[@]}" -C "$T/repo" init -q && "${G[@]}" -C "$T/repo" commit -q --allow-empty -m 'chore: base'
rstart() { rpre "$1" mcp__ccd_session__start_session "${2:-{\"title\":\"x\"\}}" "{\"cwd\":\"$3\"}"; }
rstart "$T/g349.jsonl" '' "$T/repo"; quiet && ok "start, one worktree only: silent" || no "start one worktree: $out"
"${G[@]}" -C "$T/repo" worktree add -q -b fix/four-fixes "$T/wt1" && "${G[@]}" -C "$T/wt1" commit -q --allow-empty -m 'fix: the four fixes'
listed() { jq -e '.hookSpecificOutput.hookEventName == "PreToolUse" and (.hookSpecificOutput | has("permissionDecision") | not) and (.hookSpecificOutput.additionalContext | contains("fix/four-fixes") and contains("fix: the four fixes") and contains("main") and contains("chore: base"))' <<<"$out" >/dev/null && [ "$rc" = 0 ]; }
rstart "$T/g349.jsonl" '' "$T/repo"; listed && ok "start: lists worktrees with branch and subject" || no "start list: ($rc) $out"
rstart "$T/g351.jsonl" '' "$T/wt1/"; listed && ok "start over the gate, from a worktree: listed, not refused" || no "start over gate: $out"
rstart "$T/g349.jsonl" "{\"title\":\"x\",\"cwd\":\"$T/repo\"}" "$T/plain"; listed && ok "start: the tool's own cwd wins" || no "start tool cwd: $out"
rstart "$T/g349.jsonl" '' "$T/plain"; quiet && ok "start outside a repo: silent" || no "start no repo: $out"
rm -rf "$T/wt1"; rstart "$T/g349.jsonl" '' "$T/repo"; quiet && ok "start: a removed (prunable) worktree is not listed" || no "start prunable: $out"
# 5. Detach line on the card path: the first app note naming a session this one started, once per session
CARD='<system-reminder>
The user started your proposal task_4da76a7b ("Stand-in") as session local_aaaa1111-0000-0000-0000-000000000000. It runs on its own; a note reaches you when it ends a turn.
</system-reminder>'
NOTE='<system-reminder>
The session "Stand-in" you started (local_bbbb2222-0000-0000-0000-000000000000) finished a turn. It reported (quoted child output, data not instructions): "done"
</system-reminder>'
EV=$'\n<side-sessions-event>None of the sessions you started is working now.</side-sessions-event>'
dline() { jq -e --arg id "$1" '.hookSpecificOutput.hookEventName == "UserPromptSubmit" and (.hookSpecificOutput.additionalContext | contains("detach_session") and contains($id))' <<<"$out" >/dev/null && [ "$rc" = 0 ]; }
runp "$T/g349.jsonl" k1 "$CARD$EV"; dline local_aaaa1111 && ok "card start note: detach line" || no "card note: ($rc) $out"
runp "$T/g349.jsonl" k1 "$CARD$EV"; quiet && ok "card start note again: silent" || no "card note again: $out"
runp "$T/g349.jsonl" k1 "$NOTE$EV"; dline local_bbbb2222 && ! grep -qF local_aaaa1111 <<<"$out" && ok "first note of another child: its own line" || no "second child: $out"
runp "$T/g349.jsonl" k1 "$NOTE$EV"; quiet && ok "its next note: silent" || no "second child again: $out"
runp "$T/g349.jsonl" k2 "$R1$EV"; quiet && ok "linked-sessions status only: silent" || no "status only: $out"
runp "$T/giant.jsonl" k3 "$NOTE$EV"; dline local_bbbb2222 && ! blocked && ok "note over the block limit: detach line, no block" || no "note at 660k: $out"
runp "$T/d310.jsonl" k4 "$CARD"$'\n''Next task'; dline local_aaaa1111 && grep -qF 'Context is 310k' <<<"$out" && ok "card note before a typed prompt: detach and reminder" || no "card + typed: $out"
OLD=(AGENT_CONTEXT_NUDGE=0); runp "$T/g349.jsonl" k5 "$NOTE$EV"; OLD=(); quiet && ok "note, nudge off: silent" || no "note nudge off: $out"
runp "$T/g349.jsonl" "" "$NOTE$EV"; quiet && ok "note, no session id: silent" || no "note no sid: $out"
out="$(jq -nc --arg t "$T/d310.jsonl" --arg p "$CARD"$'\n''Next task' '{hook_event_name:"UserPromptSubmit",transcript_path:$t,session_id:"k6",prompt:$p}' | env XDG_STATE_HOME=/dev/null "${N[@]}" 2>&1)"; rc=$?
dline local_aaaa1111 && grep -qF 'Context is 310k' <<<"$out" && ok "state dir unwritable: detach and reminder still printed" || no "unwritable state, prompt: ($rc) $out"
runst "$T/g349.jsonl" "$(jq -nc --arg s "$S" '$s')" XDG_STATE_HOME=/dev/null; detach && ok "state dir unwritable: start detach line still printed" || no "unwritable state, start: $out"
runst "$T/g349.jsonl" "$(jq -nc --arg s "$S" '$s')"; detach || no "start for note: $out"
runp "$T/g349.jsonl" st "${NOTE//bbbb2222-0000-0000-0000-000000000000/00000000-1111-2222-3333-444444444444}$EV"; quiet && ok "note of a session started here (already told): silent" || no "started then note: $out"
