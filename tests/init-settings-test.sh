#!/usr/bin/env bash
# Usage: tests/init-settings-test.sh <kit dir>
# agent-project-init leaves .claude/settings.json alone (no project sandbox block, decision 31); --drop-old-sandbox
# removes an old kit block only when every value in it is one the kit wrote (temp repos, temp HOME)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
export HOME="$T/home" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
S=.claude/settings.json

init_repo() { # init_repo <printf text or empty>: new repo, optional settings file, one init run (output in $T/out)
  rm -rf "${T:?}/repo"; mkdir -p "$T/repo/.claude"
  git -C "$T/repo" init -q
  if [ -n "$1" ]; then printf "$1" > "$T/repo/$S"; cp "$T/repo/$S" "$T/orig.json"; fi
  (cd "$T/repo" && bash "$KIT/project-init.sh" --yes >"$T/out" 2>&1)
}
same() { cmp -s "$T/orig.json" "$T/repo/$S"; }

init_repo '{\n    "hooks": {\n        "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "x" } ] } ]\n    },\n    "permissions": { "deny": ["Read(./.env)"] }\n}\n'
same && ok "owner settings.json kept byte for byte" || no "owner settings.json changed"
grep -q "older kit" "$T/out" && no "old-sandbox note without a sandbox block" || ok "no old-sandbox note"

init_repo '{\n    "sandbox": { "network": { "allowedDomains": ["x.com"] }, "filesystem": { "denyWrite": ["./.git/hooks"] } },\n    "env": {"A": "1"}\n}\n'
same && ok "old sandbox block left as it is" || no "old sandbox block changed"
grep -q "older kit and does nothing now" "$T/out" && ok "old-sandbox note shown" || no "old-sandbox note missing"

grep -q -- '--drop-old-sandbox' "$T/out" && ok "note names --drop-old-sandbox" || no "note without the flag"

# --drop-old-sandbox: kit values only (component domain, owner domain from .agent-stack.json, kit denyWrite)
drop_run() { (cd "$T/repo" && bash "$KIT/project-init.sh" --yes --drop-old-sandbox >"$T/out" 2>&1); }
init_repo '{\n    "env": {"A": "1"},\n    "sandbox": {\n        "network": {"allowedDomains": ["cdn.playwright.dev", "owner.example.com"]},\n        "filesystem": {"denyWrite": ["./.git/hooks", "./.mcp.json"]}\n    }\n}\n'
jq '.sandbox = {"allowedDomains": ["owner.example.com"]}' "$T/repo/.agent-stack.json" > "$T/a.tmp" && mv "$T/a.tmp" "$T/repo/.agent-stack.json"
drop_run
jq -e '(has("sandbox") | not) and .env.A == "1"' "$T/repo/$S" >/dev/null && grep -q '^    "env"' "$T/repo/$S" \
  && ok "drop: kit-only block removed, owner keys and 4-space indent kept" || no "drop kit-only: $(cat "$T/repo/$S")"
grep -q 'old kit sandbox block removed' "$T/out" && ok "drop: reported" || no "drop report"

# --drop-old-sandbox: a value the kit never wrote keeps the block, and the report names it
init_repo '{\n  "sandbox": {"network": {"allowedDomains": ["cdn.playwright.dev", "mine.example.org"]}, "enabled": false}\n}\n'
drop_run
same && ok "drop: block with owner values kept byte for byte" || no "drop changed owner block"
grep -q 'kept: it has values the kit never wrote (enabled, mine.example.org)' "$T/out" && ok "drop: extra values named" || no "drop extra: $(grep -i sandbox "$T/out")"

init_repo ''
[ ! -e "$T/repo/$S" ] && ok "no settings file: none created" || no "settings file created"
[ ! -e "$T/repo/.claude/settings.local.json" ] && ok "no empty settings.local.json" || no "settings.local.json created"
jq -e 'has("sandbox") | not' "$T/repo/.agent-stack.json" >/dev/null && ok "new .agent-stack.json has no sandbox key" || no "sandbox key in new state"

# re-init: the kept release-please-config.json (never rewritten) sets release_type, so the two never disagree
rt() { jq -r .release_type "$T/repo/.agent-stack.json"; }
reinit() { (cd "$T/repo" && bash "$KIT/project-init.sh" --yes >"$T/out" 2>&1); }
[ "$(rt)" = simple ] && ok "first init: release_type simple" || no "first init release_type: $(rt)"
touch "$T/repo/mix.exs"; reinit
[ "$(rt)" = simple ] && ok "re-init keeps the release type of release-please-config.json" || no "re-init release_type: $(rt)"
rm "$T/repo/release-please-config.json"; reinit
[ "$(rt)" = elixir ] && ok "no release-please config: detected type" || no "no config release_type: $(rt)"

# project rules: brand rules only in brand repos, and every generated rule file together fits the PROJECT budget
export AGENT_TEMPLATE="$KIT/project-template"
rm -rf "${T:?}/repo"; mkdir -p "$T/repo"; git -C "$T/repo" init -q
(cd "$T/repo" && bash "$KIT/project-init.sh" --yes >"$T/out" 2>&1)
[ ! -e "$T/repo/.claude/rules/brands.md" ] && ! grep -q 'BRAND-2' "$T/repo/AGENTS.md" && ok "no brands: no brand rules" || no "brand rules in a repo with no brands"
rm -rf "${T:?}/repo"; mkdir -p "$T/repo"; git -C "$T/repo" init -q
(cd "$T/repo" && bash "$KIT/project-init.sh" --yes --with web,brands >"$T/out" 2>&1)
grep -q 'BRAND-2' "$T/repo/.claude/rules/brands.md" && ok "brands: rules file written" || no "no brands.md: $(tail -3 "$T/out")"
sed -n "/forge.md <<'EOF'/,/^EOF/p" "$KIT/lib/access-setup.sh" | sed '1d;$d' > "$T/repo/.claude/rules/forge.md"
[ -s "$T/repo/.claude/rules/forge.md" ] && [ -s "$T/repo/.claude/rules/browser.md" ] || no "rule files missing for the budget check"
size="$(python3 "$KIT/token-audit.py" --repo "$T/repo" | grep 'project CLAUDE.md size')"
grep -q '^PASS' <<<"$size" && ok "web + brands + forge rules: $size" || no "project rules over budget: $size"
# an older CLAUDE.md with the brand rules inside: not written twice
rm "$T/repo/.claude/rules/brands.md" "$T/repo/.agent-stack.json"; printf '**Brand rules:**\n- x\n' >> "$T/repo/CLAUDE.md"
(cd "$T/repo" && bash "$KIT/project-init.sh" --yes --with web,brands >"$T/out" 2>&1)
[ ! -e "$T/repo/.claude/rules/brands.md" ] && ok "older CLAUDE.md with brand rules: no second copy" || no "brand rules twice"
# rules for any AI: AGENTS.md holds them, CLAUDE.md is a link to it (an @AGENTS.md import is skipped when Claude Code starts in a
# subfolder); a repo's own CLAUDE.md is never moved or shadowed by an empty template
new() { rm -rf "${T:?}/repo"; mkdir -p "$T/repo"; git -C "$T/repo" init -q; }
link() { [ "$(readlink "$T/repo/CLAUDE.md")" = AGENTS.md ]; }
new; reinit; link && grep -q 'PRJ-1' "$T/repo/CLAUDE.md" && ok "new repo: AGENTS.md, CLAUDE.md links to it" || no "new repo rule files"
reinit; link && ! grep -q '+ CLAUDE.md' "$T/out" && ok "second run: link kept" || no "second run: $(grep CLAUDE "$T/out")"
rm "$T/repo/CLAUDE.md"; reinit; [ ! -L "$T/repo/CLAUDE.md" ] && ok "link the owner deleted is not made again" || no "deleted link came back"
new; echo '# own rules' > "$T/repo/CLAUDE.md"; reinit
[ ! -e "$T/repo/AGENTS.md" ] && [ ! -L "$T/repo/CLAUDE.md" ] && [ "$(cat "$T/repo/CLAUDE.md")" = "# own rules" ] && ok "own CLAUDE.md: kept, no empty AGENTS.md" || no "own CLAUDE.md"
step="$(sed -n "s/.*any AI: '\\(git mv [^']*\\)'.*/\\1/p" "$T/out")"; git -C "$T/repo" add -A
(cd "$T/repo" && eval "${step:-false}") && link && ok "own CLAUDE.md: the printed owner step works as it is" || no "owner step: '$step'"
reinit; ! grep -q 'git mv CLAUDE.md' "$T/out" && link && [ "$(cat "$T/repo/AGENTS.md")" = "# own rules" ] && ok "after the move: no step, own text kept" || no "after the move"
new; echo '# own rules' > "$T/repo/AGENTS.md"; reinit
link && [ "$(cat "$T/repo/AGENTS.md")" = "# own rules" ] && ok "own AGENTS.md: kept, CLAUDE.md links to it" || no "own AGENTS.md"
if command -v claude >/dev/null 2>&1; then   # the real thing, from the root and from a subfolder (local fake API, no login)
  new; reinit; mkdir -p "$T/repo/sub"; sed -n "/<<'P'/,/^P$/p" "$KIT/tests/output-style-test.sh" | sed '1d;$d' > "$T/api.py"
  python3 "$T/api.py" "$T" & api=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/port" ] && break; sleep 0.5; done
  for d in repo repo/sub; do
    : > "$T/requests"
    (cd "$T/$d" && env -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_CODE_OAUTH_TOKEN -u CLAUDE_CONFIG_DIR ANTHROPIC_API_KEY=test NO_PROXY=127.0.0.1 no_proxy=127.0.0.1 \
      ANTHROPIC_BASE_URL="http://127.0.0.1:$(cat "$T/port")" timeout 60 claude -p hi </dev/null >/dev/null 2>&1)
    grep -q 'PRJ-1' "$T/requests" && ok "claude loads AGENTS.md through the link from $d/" || no "AGENTS.md not sent from $d/ ($(wc -l < "$T/requests") requests)"
  done
  kill "$api"
else echo "SKIP no claude binary: the load check did not run"; fi
exit "$fails"
