# shellcheck shell=bash
# Sourced by tests/context-nudge-test.sh after part3 (uses KIT, T, N, ok, no, rpre, denied, quiet, runst, detach, S).
# 6. The context gate on Edit and Write: over the limit the main session may only edit notes, plans, memory, lessons and temp files
rc=0; H=(HOME=/h/u CLAUDE_CONFIG_DIR= TMPDIR=)   # no real home, so a path outside temp is judged by its text alone
redit() { rpre "$1" "$2" "$(jq -nc --arg p "$3" '{file_path:$p}')" "${4:-{\}}" "${H[@]}" "${@:5}"; }
ln -s /w/app/main.py "$T/link.md"; ln -s /w/app "$T/dir"
for p in /w/app/main.py /w/app/README.md /w/app/state.py /w/app/plan.ts /w/app/restated.md /w/app/planner.md /w/app/package.json \
  /w/app/state/view.md /w/app/my-state.d/x.md /w/app/plans/run.sh /w/app/docs/guide.md /tmp/../w/x.md /tmpx/a.py "$T/link.md" "$T/dir/x.py" \
  /h/u/.claude/settings.json /h/u/.claude/CLAUDE.md /h/u/.claude/projects/p/other/x.md /h/u/.claude/skills/memory/x.md src/main.py ''; do
  redit "$T/g251.jsonl" Edit "$p" '{"cwd":"/w/app"}'; denied && ok "edit gate: refused (${p/#$T/T})" || no "edit gate $p: ($rc) $out"
done
for p in /tmp/a.py /var/tmp/x/b.sh "$T/new/c.ts" /h/u/.claude/plans/x.md /h/u/.claude/projects/-w-app/memory/MEMORY.md \
  /h/u/.claude/agent-stack/lessons-inbox.md /w/app/docs/lessons/build.md /w/kit/LESSONS-INBOX.md /w/kit/LESSONS-LOG.md /w/app/STATE.md \
  /w/app/state.json /w/app/task-state.md /w/app/docs/handover_2.txt /w/app/hand-off.md /w/app/handoff.v2.md /w/app/plan-gate.md /w/app/progress.md \
  /w/app/todo.txt /w/app/.notes.md /w/app/open-items.md /w/app/lessons.md /w/app/docs/plans/2030-01-01-gate.md /w/app/handover/a.md \
  /w/app/handovers/b.txt notes.md; do
  redit "$T/g251.jsonl" Write "$p" '{"cwd":"/w/app"}'; quiet && ok "edit gate: passes (${p/#$T/T})" || no "edit gate, allowed $p: ($rc) $out"
done
redit "$T/g251.jsonl" Edit a.py '{"cwd":"/tmp"}'; quiet && ok "edit gate: a relative path is judged from the hook's cwd" || no "edit gate relative: $out"
redit "$T/g251.jsonl" Edit /x/t/a.py '{}' TMPDIR=/x/t; quiet && ok "edit gate: \$TMPDIR passes" || no "edit gate TMPDIR: $out"
redit "$T/g251.jsonl" Edit /x/c/plans/a.md '{}' CLAUDE_CONFIG_DIR=/x/c; quiet && ok "edit gate: \$CLAUDE_CONFIG_DIR passes" || no "edit gate config dir: $out"
redit "$T/g251.jsonl" Edit /x/c/projects/p/memory/a.md '{}' CLAUDE_CONFIG_DIR=/x/c; quiet && ok "edit gate: memory under \$CLAUDE_CONFIG_DIR passes" || no "edit gate config memory: $out"
out="$(jq -nc --arg t "$T/g251.jsonl" '{hook_event_name:"PostToolUse",tool_name:"Read",transcript_path:$t,session_id:"e1"}' | env XDG_STATE_HOME="$T/state" "${N[@]}" 2>&1)"
grep -qF 'agents and edits are refused here' <<<"$out" && ok "reminder inside a turn names both refusals" || no "in-turn text: $out"
redit "$T/g249.jsonl" Edit /w/app/main.py; quiet && ok "edit gate: under 250k passes" || no "edit gate under: $out"
redit "$T/g251.jsonl" Edit /w/app/main.py '{"agent_id":"a1"}'; quiet && ok "edit gate: subagent passes" || no "edit gate subagent: $out"
mkdir -p "$T/subagents"; cp "$T/g251.jsonl" "$T/subagents/e.jsonl"
redit "$T/subagents/e.jsonl" Write /w/app/main.py; quiet && ok "edit gate: subagent transcript passes" || no "edit gate subagents path: $out"
redit "$T/g251.jsonl" Edit /w/app/main.py '{}' AGENT_CONTEXT_GATE=0; quiet && ok "edit gate off (0): passes" || no "edit gate off: $out"
redit "$T/nope.jsonl" Edit /w/app/main.py; quiet && ok "edit gate: missing transcript passes" || no "edit gate missing: $out"
for i in '{}' '["x"]' '"x"' null '{"file_path":7}' '{"file_path":["/tmp/a"]}'; do
  rpre "$T/g251.jsonl" Edit "$i" '{}' "${H[@]}"; denied && ok "edit gate: malformed input refused ($i)" || no "edit gate malformed $i: ($rc) $out"
done
rpre "$T/g251.jsonl" Read '{"file_path":"/w/app/main.py"}'; quiet && ok "edit gate: Read passes" || no "edit gate Read: $out"
redit "$T/g251.jsonl" Edit /w/app/main.py
jq -e '.hookSpecificOutput.permissionDecisionReason | contains("edit") and contains("Edit and Write still pass") and contains("handover") and contains("memory") and contains("temp") and contains("A review still runs")' <<<"$out" >/dev/null \
  && ok "edit gate: refusal names the allowed files and the review path" || no "edit gate text: $out"
# The module missing beside the hook: every refusal is off, silently; the prompt reminder still works
mkdir -p "$T/alone"; cp "$KIT/context-nudge.py" "$T/alone/agent-context-nudge"; WITH=("${N[@]}"); N=(python3 "$T/alone/agent-context-nudge")
redit "$T/g251.jsonl" Edit /w/app/main.py; quiet && ok "module missing: Edit passes, silent" || no "module missing, Edit: ($rc) $out"
rpre "$T/g251.jsonl" Agent '{"prompt":"x"}'; quiet && ok "module missing: Agent passes, silent" || no "module missing, Agent: ($rc) $out"
run "$T/over.jsonl" AGENT_CONTEXT_NUDGE=150k; grep -qF 'Context is 160k' <<<"$out" && [ "$rc" = 0 ] && ok "module missing: the prompt reminder still works" || no "module missing, prompt: ($rc) $out"
cp "$KIT/context_gate.py" "$T/alone/" 2>/dev/null; redit "$T/g251.jsonl" Edit /w/app/main.py; denied && ok "installed name with the module beside it: refused" || no "installed name: ($rc) $out"
N=("${WITH[@]}")
