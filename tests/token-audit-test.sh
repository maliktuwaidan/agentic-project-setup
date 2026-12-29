#!/usr/bin/env bash
# Usage: tests/token-audit-test.sh <kit dir>
# agent-token-audit finds enabled plugins from installed_plugins.json (also ones with no .claude-plugin/plugin.json)
# and from a plugin.json search; only a plugin found by neither gets the "not measured" warning (temp HOME).
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/.claude/plugins"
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
[ -n "${2:-}" ] && [ "$1" -le "$2" ] && ok "03b-MAIN.md $1 / $2 tok" || no "03b-MAIN.md over budget: ${1:-?} / ${2:-?} tok (shorten a rule, or move text to a token-cost row)"
# every on-demand file MAIN.md points to is installed by the bootstrap (a pointer to a file that is not there loses the rule)
( # the real installer in a temp home, then the real checks; a link of the owner's own stays
  export HOME="$T/rules"; mkdir -p "$HOME/.claude/output-styles" "$HOME/.claude/agents" "$HOME/.claude/skills/lesson"
  # shellcheck disable=SC1091
  source "$KIT/bootstrap.sh" >/dev/null 2>&1; set +e
  CLAUDE_DIR="$HOME/.claude"; BACKUP_DIR="$HOME/bk"; KIT_LINK="$HOME/.agents/agent-stack"
  cp "$KIT/output-styles/agent-stack.md" "$CLAUDE_DIR/output-styles/"; cp "$KIT/skills/lesson/SKILL.md" "$CLAUDE_DIR/skills/lesson/"
  install_agents >/dev/null 2>&1; install_rules >/dev/null 2>&1; install_rules >/dev/null 2>&1
  ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; }; warn() { echo "WARN $*"; }
  chk() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
  verify_rules
  for n in $(grep -oh '`[A-Z]*\.md`' "$KIT/03b-MAIN.md" | tr -d '`' | sort -u); do case "$n" in GLOSSARY.md|CHANGELOG.md|LOG.md) ;; *) chk "MAIN.md names $n: in the kit folder" test -s "$KIT_LINK/$n" ;; esac; done
  chk "lean-worker: neutral text, then the tool's own steps" grep -q 'WORK-22' "$CLAUDE_DIR/agents/lean-worker.md"
  chk "links stay links after a second run" test -L "$KIT_LINK" -a -L "$CLAUDE_DIR/agent-stack/skills" -a ! -e "$CLAUDE_DIR/skills/skills"
  rm "$KIT_LINK"; mkdir "$KIT_LINK"; echo mine > "$KIT_LINK/x"; install_rules >/dev/null 2>&1; chk "a real folder of the owner there stays" grep -qx mine "$KIT_LINK/x"
) > "$T/rules.out"
cat "$T/rules.out"; { [ "$(grep -c '^PASS' "$T/rules.out")" -ge 14 ] && ! grep -q '^FAIL' "$T/rules.out"; } || no "rule files install"
# each kit SKILL.md stays whole after a compaction (about the first 5,000 tokens are kept)
body_max="$(sed -n 's/^ *"SKILL_BODY": \([0-9]*\).*/\1/p' "$KIT/token-audit.py")"
for f in "$KIT"/skills/*/SKILL.md; do
  n=$(($(wc -m < "$f") * 10 / 36)); s="$(basename "$(dirname "$f")")"
  [ -n "$body_max" ] && [ "$n" -le "$body_max" ] && ok "skill $s $n / $body_max tok" || no "skill $s over budget: $n / ${body_max:-?} tok (move detail to a file beside SKILL.md)"
done
# the audit itself fails a kit skill over the limit, and leaves an upstream skill alone
big() { mkdir -p "$T/.claude/skills/$1"; { printf -- '---\nname: %s\ndescription: d\n---\n' "$1"; head -c 17000 /dev/zero | tr '\0' x; } > "$T/.claude/skills/$1/SKILL.md"; echo "$2" > "$T/.claude/skills/$1/.agent-stack"; }
big kitbig agent-stack; big upbig owner/repo@v1
out="$(cd "$T" && python3 "$KIT/token-audit.py" --global 2>&1)"
grep -q 'FAIL *kit skill kitbig size' <<<"$out" && ok "kit skill over the limit fails" || no "kitbig not reported"
grep -q 'upbig size' <<<"$out" && no "upstream skill reported" || ok "upstream skill not judged"
# an over-budget kit skill reports the overage and the tokens of each section
mkdir -p "$T/.claude/skills/secs"; echo agent-stack > "$T/.claude/skills/secs/.agent-stack"
{ printf -- '---\nname: secs\ndescription: d\n---\n## Alpha\n'; head -c 400 /dev/zero | tr '\0' a; printf '\n## Beta\n'; head -c 200 /dev/zero | tr '\0' b; } > "$T/.claude/skills/secs/SKILL.md"
line="$(cd "$T" && AGENT_TOKEN_BUDGET_SKILL_BODY=50 python3 "$KIT/token-audit.py" --global 2>&1 | grep 'kit skill secs size')"
grep -q 'over by' <<<"$line" && grep -q '## Alpha [0-9]' <<<"$line" && grep -q '## Beta [0-9]' <<<"$line" && ok "kit skill overage lists sections" || no "no section counts: $line"
# parts that each pass must pass together: core + project + ponytail's subagent text (794 tok, CI 2026-12-18)
b() { sed -n "s/^ *\"$1\": \([0-9]*\).*/\1/p" "$KIT/token-audit.py"; }
# project rules: CLAUDE.md links to or imports AGENTS.md; big rules are judged by the budget, not as a large import; no CLAUDE.md: AGENTS.md counts
P="$T/prj"; mkdir -p "$P"; { echo '# r'; head -c 2500 /dev/zero | tr '\0' x; echo; } > "$P/AGENTS.md"; printf '@AGENTS.md\n' > "$P/CLAUDE.md"
prj() { (cd "$P" && python3 "$KIT/token-audit.py" --repo . 2>&1) | grep -E 'project CLAUDE.md size|large @import in CLAUDE'; }
grep -q '^PASS.* 69[0-9] / ' <<<"$(prj)" && ! grep -q 'large @import' <<<"$(prj)" && ok "AGENTS.md through CLAUDE.md counted" || no "AGENTS.md import: $(prj)"
ln -sf AGENTS.md "$P/CLAUDE.md"; grep -q ' 69[0-9] / ' <<<"$(prj)" && ok "CLAUDE.md as a link counted once" || no "AGENTS.md link: $(prj)"
rm "$P/CLAUDE.md"; grep -q ' 69[0-9] / ' <<<"$(prj)" && ok "AGENTS.md alone counted" || no "AGENTS.md alone: $(prj)"
[ $(($(b CORE) + $(b PROJECT) + 794)) -le "$(b SUBAGENT)" ] && ok "subagent budget covers its parts" || no "subagent budget below CORE + PROJECT + ponytail"
# a 200K window lists 8,000 characters of descriptions: warn only there, and not when the owner raised it
skill "$T/.claude" long "$(printf 'x%.0s' $(seq 1 9000))"
w200() { (cd "$T" && env "$@" python3 "$KIT/token-audit.py" --global 2>&1) | grep -c 'descriptions on a 200K window'; }
[ "$(w200 A=1)" = 0 ] && ok "1M window: no listing warning" || no "listing warning on 1M"
[ "$(w200 CLAUDE_CODE_DISABLE_1M_CONTEXT=1)" = 1 ] && ok "1M off: listing warning" || no "no listing warning with 1M off"
[ "$(w200 ANTHROPIC_MODEL=claude-opus-4-6)" = 1 ] && ok "opus 4.6: listing warning" || no "no listing warning on opus 4.6"
[ "$(w200 'ANTHROPIC_MODEL=claude-opus-4-6[1m]')" = 0 ] && ok "opus 4.6 [1m]: no listing warning" || no "listing warning on [1m]"
[ "$(w200 CLAUDE_CODE_DISABLE_1M_CONTEXT=1 SLASH_COMMAND_TOOL_CHAR_BUDGET=20000)" = 0 ] && ok "raised listing budget: no warning" || no "warning with a raised budget"
# an own skill with the name of an enabled plugin's skill is listed twice: warn, never fail
twice() { (cd "$R" && python3 "$KIT/token-audit.py" "$@" 2>&1) | grep -E '^[A-Z]+ +skill .* twice'; }
has() { local w; w="$(twice "${@:2}")"; grep -q -- "$1" <<<"$w"; }   # no grep -q on the pipe: it closes early and pipefail reads that as a miss
[ -z "$(twice --global)" ] && ok "no copied skill: no warning" || no "copied skill warning: $(twice --global)"
mkdir -p "$T/src"; skill "$T/src" vet-skill "Checks things for the vetted marketplace test"; ln -s "$T/src/skills/vet-skill" "$T/.claude/skills/vet-skill"
w="$(twice --global)"
[ "$(grep -c . <<<"$w")" = 1 ] && grep -q '^WARN .*skill vet-skill twice.*plugin vet@vetted-market.*about 1[0-9] tok' <<<"$w" && ok "linked copy of a plugin skill warns, with plugin and cost" || no "copy: $w"
skill "$T/.claude" std-skill "An older copy with other words"; has std-skill --global && ok "same name, other text: warns (an old copy)" || no "old copy not seen"
echo owner/repo@v1 > "$T/.claude/skills/std-skill/.agent-stack"; has std-skill --global && no "kit-managed skill warns" || ok "skill the kit manages: no warning"
rm "$T/.claude/skills/std-skill/.agent-stack"; sed -i '2i disable-model-invocation: true' "$T/.claude/skills/std-skill/SKILL.md"; has std-skill --global && no "unlisted skill warns" || ok "unlisted skill: no warning"
skill "$R/.claude" legacy-skill "Copy inside a repo"; has "repo/.claude/skills/legacy-skill" --repo . && ! has legacy-skill --global && ok "copy in the repo: warns with --repo only" || no "repo copy: $(twice --repo .)"
jq '.enabledPlugins["vet@vetted-market"] = false' "$T/.claude/settings.json" > "$T/s.json" && cp "$T/s.json" "$T/.claude/settings.json"
has vet-skill --global && no "disabled plugin warns" || ok "plugin turned off: no warning"
# the real first request, read from the newest session transcript: a WARN over budget, never a FAIL
fr() { (cd "$T" && env "$@" python3 "$KIT/token-audit.py" --global 2>&1) | grep -E 'first request of the newest session|Traceback'; }
pad() { head -c "$1" /dev/zero | tr '\0' x; }
use() { echo "{\"type\":\"assistant\",\"message\":{\"usage\":{\"input_tokens\":2,\"cache_creation_input_tokens\":$1,\"cache_read_input_tokens\":10000,\"output_tokens\":90000}}}"; }
line="$(fr A=1)"; [[ $line == SKIP*"no session transcript"* ]] && ok "no transcript: skipped" || no "no transcript: $line"
S="$T/.claude/projects/p"; mkdir -p "$S"
use 90000 > "$S/old.jsonl"; touch -d 2020-01-01 "$S/old.jsonl"
{ echo "{\"type\":\"attachment\",\"attachment\":{\"type\":\"skill_listing\",\"content\":\"$(pad 900)\"}}"
  echo "{\"type\":\"system\",\"subtype\":\"init_note\",\"content\":\"$(pad 600)\"}"
  echo '{broken'
  echo "{\"type\":\"user\",\"message\":{\"content\":\"$(pad 300)\"}}"
  echo '{"type":"attachment","attachment":{"type":"date"}}'
  echo "{\"type\":\"api-request-blob\",\"message\":\"$(pad 5000)\"}"   # the client's request log, not context
  use 30000; use 80000; } > "$S/new.jsonl"
line="$(fr A=1)"
[[ $line == PASS*": 40,002 tok"*"attachment/skill_listing 9"??" chars, system/init_note 6"??" chars, user 3"??" chars"* ]] \
  && ok "first request: newest transcript, three largest records, broken line skipped" || no "first request: $line"
line="$(fr AGENT_TOKEN_BUDGET_FIRST_REQUEST=40001)"
[[ $line == WARN*"40,002 tok"*"budget 40,001"*"attachment/skill_listing"*"switch off unused plugins, skills and connectors"* ]] \
  && ok "over budget: warns with the hint" || no "over budget: $line"
use 50000 > "$S/new.jsonl"; line="$(fr A=1)"; [[ $line == WARN*"budget 50,000"* ]] && ok "default budget 50,000" || no "default budget: $line"
echo '{"type":"assistant","message":"no usage"}' > "$S/new.jsonl"
line="$(fr A=1)"; [[ $line == SKIP* ]] && ok "no usage: skipped" || no "no usage: $line"
echo "fails=$fails"; [ "$fails" = 0 ]
