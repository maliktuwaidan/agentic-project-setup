#!/usr/bin/env bash
# Usage: tests/shot-guard-test.sh <kit dir>
# Decision 62: the screenshot hook. Refuses full page, device pixels and main/body/html; everything else passes. Temp HOME.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; export HOME="$T" XDG_CONFIG_HOME="$T/.config"; unset CLAUDE_CONFIG_DIR AGENT_SHOT_GUARD
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh" >/dev/null 2>&1; set +eE; trap - ERR EXIT
s="$T/settings.json"
echo '{"hooks":{"PreToolUse":[{"matcher":"mcp__.*__browser_take_screenshot","hooks":[{"type":"command","command":"mine"}]}]}}' > "$s"
merge_settings "$s" >/dev/null; add_shot_guard "$s"; cp "$s" "$T/1.json"
merge_settings "$s" >/dev/null; add_shot_guard "$s"
cmp -s "$s" "$T/1.json" && ok "a second update changes nothing" || no "not idempotent"
jq -e '[.hooks.PreToolUse[].hooks[].command | select(contains("AGENT_SHOT_GUARD"))] | length == 1' "$s" >/dev/null && ok "hook there once" || no "hook count"
jq -e '[.hooks.PreToolUse[].hooks[].command] | index("mine") != null' "$s" >/dev/null && ok "own screenshot hook kept" || no "own hook lost"
shot_guard_ok "$s" && ok "verify passes" || no "verify"
cmd="$(jq -r '.hooks.PreToolUse[].hooks[].command | select(contains("AGENT_SHOT_GUARD"))' "$s")"
hook() { printf '{"tool_name":"mcp__playwright__browser_take_screenshot","tool_input":%s}' "$1" | sh -c "$cmd"; }
deny() { [ "$(hook "$1" | jq -r '.hookSpecificOutput.permissionDecision' 2>/dev/null)" = deny ] && ok "refused: $1" || no "not refused: $1"; }
pass() { local o; o="$(hook "$1")" && [ -z "$o" ] && ok "passes: $1" || no "should pass: $1 ($o)"; }
deny '{"fullPage":true}'; deny '{"type":"jpeg","scale":"device"}'; deny '{"target":"main"}'; deny '{"target":" BODY "}'
pass '{}'; pass '{"type":"jpeg"}'; pass '{"target":"e12"}'; pass '{"target":"main > .card"}'; pass '{"fullPage":false,"scale":"css"}'; pass 'null'
[ -z "$(echo 'not json' | sh -c "$cmd" 2>&1)" ] && ok "bad input: passes" || no "bad input"
[ -z "$(export AGENT_SHOT_GUARD=0; hook '{"fullPage":true}')" ] && ok "AGENT_SHOT_GUARD=0: off" || no "switch"
rm -rf "$T"
exit "$fails"
