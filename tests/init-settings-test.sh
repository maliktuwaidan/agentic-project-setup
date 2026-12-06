#!/usr/bin/env bash
# Usage: tests/init-settings-test.sh <kit dir>
# agent-project-init leaves .claude/settings.json alone (no project sandbox block, decision 31) (temp repos, temp HOME)
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T=/tmp/init-settings-test
rm -rf /tmp/init-settings-test; mkdir -p "$T/home"
export HOME="$T/home" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
S=.claude/settings.json

init_repo() { # init_repo <printf text or empty>: new repo, optional settings file, one init run (output in $T/out)
  rm -rf /tmp/init-settings-test/repo; mkdir -p "$T/repo/.claude"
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

init_repo ''
[ ! -e "$T/repo/$S" ] && ok "no settings file: none created" || no "settings file created"
[ ! -e "$T/repo/.claude/settings.local.json" ] && ok "no empty settings.local.json" || no "settings.local.json created"
jq -e 'has("sandbox") | not' "$T/repo/.agent-stack.json" >/dev/null && ok "new .agent-stack.json has no sandbox key" || no "sandbox key in new state"

exit "$fails"
