#!/usr/bin/env bash
# Usage: tests/token-audit-test.sh <kit dir>
# agent-token-audit finds enabled plugins from installed_plugins.json (also ones with no .claude-plugin/plugin.json)
# and from a plugin.json search; only a plugin found by neither gets the "not measured" warning (temp HOME).
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T=/tmp/token-audit-test
rm -rf /tmp/token-audit-test; mkdir -p "$T/.claude/plugins"
export HOME="$T"; unset CLAUDE_CONFIG_DIR
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
P="$T/.claude/plugins"
skill() { mkdir -p "$1/skills/$2"; printf -- '---\nname: %s\ndescription: %s\n---\nbody\n' "$2" "$3" > "$1/skills/$2/SKILL.md"; }
# inline plugin: no .claude-plugin/plugin.json, path only in installed_plugins.json (v2 list)
skill "$P/cache/vetted-market/vet/1.0.0" vet-skill "Checks things for the vetted marketplace test"
# plugin with plugin.json, not in installed_plugins.json (found by the search)
mkdir -p "$P/cache/m/std/2.0.0/.claude-plugin"; echo '{"name":"std"}' > "$P/cache/m/std/2.0.0/.claude-plugin/plugin.json"
skill "$P/cache/m/std/2.0.0" std-skill "Standard plugin skill for the test"
# v1 object form
skill "$P/cache/old/legacy/0.1.0" legacy-skill "Legacy format plugin skill for the test"
# directory-source marketplace: read in place, the recorded cache path does not exist, folder name differs from the plugin name
M="$T/market"; mkdir -p "$M/.claude-plugin"; skill "$M/plugins/tob-dirp" dirp-skill "Plugin read in place from a directory marketplace"
echo '{"name":"dirmarket","plugins":[{"name":"dirp","source":"./plugins/tob-dirp"}]}' > "$M/.claude-plugin/marketplace.json"
echo "{\"dirmarket\": {\"source\": {\"source\": \"directory\", \"path\": \"$M\"}, \"installLocation\": \"$M\"}}" > "$P/known_marketplaces.json"
cat > "$P/installed_plugins.json" <<J
{"version": 2, "plugins": {
  "vet@vetted-market": [{"scope": "user", "installPath": "$P/cache/vetted-market/vet/1.0.0", "version": "1.0.0"}],
  "legacy@old": {"installPath": "$P/cache/old/legacy/0.1.0", "version": "0.1.0"},
  "dirp@dirmarket": [{"scope": "user", "installPath": "$P/cache/dirmarket/dirp/1.0.0", "version": "1.0.0"}]
}}
J
echo '{"enabledPlugins": {"vet@vetted-market": true, "std@m": true, "legacy@old": true, "ghost@m": true, "dirp@dirmarket": true}}' > "$T/.claude/settings.json"
out="$(cd "$T" && python3 "$KIT/token-audit.py" --global 2>&1)"
grep -q 'vet@vetted-market descriptions (1)' <<<"$out" && ok "inline plugin measured from installed_plugins.json" || no "inline plugin: $(grep -i vet <<<"$out")"
grep -q 'std@m descriptions (1)' <<<"$out" && ok "plugin.json search still works" || no "std plugin"
grep -q 'legacy@old descriptions (1)' <<<"$out" && ok "v1 installed_plugins.json entry" || no "legacy plugin"
grep -q 'dirp@dirmarket descriptions (1)' <<<"$out" && ok "directory marketplace plugin measured in place" || no "directory plugin: $(grep -i dirp <<<"$out")"
[ "$(grep -c 'install folder not found' <<<"$out")" = 1 ] && grep -q 'plugin ghost@m.*install folder not found' <<<"$out" \
  && ok "only the missing plugin warns" || no "warnings: $(grep 'install folder' <<<"$out")"
# agents in ~/.claude/agents are listed to the main session: they count in the descriptions budget
desc() { (cd "$T" && python3 "$KIT/token-audit.py" --global 2>&1) | sed -n 's/^.*All descriptions[^0-9]*\([0-9][0-9]*\).*$/\1/p' | head -1; }
before="$(desc)"; mkdir -p "$T/.claude/agents"
printf -- '---\nname: big\ndescription: %s\n---\nbody\n' "$(printf 'x%.0s' $(seq 1 360))" > "$T/.claude/agents/big.md"
after="$(desc)"
[ -n "$before" ] && [ "$((after - before))" -ge 100 ] && ok "user agent descriptions counted ($before -> $after tok)" || no "agent descriptions: $before -> $after"
# Playwright MCP with no --browser starts Google Chrome, which the kit does not install (decision 41)
R="$T/repo"; mkdir -p "$R"
echo '{"mcpServers":{"playwright":{"command":"npx","args":["-y","@playwright/mcp@0.0.86","--headless","--isolated","--console-level","error","--codegen","none"]}}}' > "$R/.mcp.json"
grep -q 'playwright MCP browser' <<<"$(cd "$R" && python3 "$KIT/token-audit.py" --repo . 2>&1)" && ok "MCP with no --browser warns" || no "no MCP browser warning"
jq '.mcpServers.playwright.args += ["--browser","chromium"]' "$R/.mcp.json" > "$T/m.json" && cp "$T/m.json" "$R/.mcp.json"
grep -q 'playwright MCP browser' <<<"$(cd "$R" && python3 "$KIT/token-audit.py" --repo . 2>&1)" && no "warns with --browser chromium" || ok "MCP with --browser chromium: no warning"
# the kit's MAIN.md fits its budget here, in the lint job, not 30 min later in the install job's verify
main_tok="$(python3 -c 'import re, sys
s = open(sys.argv[1] + "/token-audit.py").read()
cpt = float(re.search(r"^CHARS_PER_TOKEN = ([0-9.]+)", s, re.M).group(1))
budget = int(re.search(r"\"MAIN_RULES\": (\d+)", s).group(1))
print(round(len(open(sys.argv[1] + "/03b-MAIN.md").read()) / cpt), budget)' "$KIT")"
set -- $main_tok
[ -n "${2:-}" ] && [ "$1" -le "$2" ] && ok "03b-MAIN.md $1 / $2 tok" || no "03b-MAIN.md over budget: ${1:-?} / ${2:-?} tok (move text to a token-cost row)"
echo "fails=$fails"; rm -rf /tmp/token-audit-test; [ "$fails" = 0 ]
