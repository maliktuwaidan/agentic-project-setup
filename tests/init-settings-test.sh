#!/usr/bin/env bash
# Usage: tests/init-settings-test.sh <kit dir>
# agent-project-init sandbox merge keeps the owner's .claude/settings.json layout (temp repos, temp HOME)
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T=/tmp/init-settings-test
rm -rf /tmp/init-settings-test; mkdir -p "$T/home"
export HOME="$T/home" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
S=.claude/settings.json

init_repo() { # init_repo <printf text or empty>: new repo, optional settings file, one init run
  rm -rf /tmp/init-settings-test/repo; mkdir -p "$T/repo/.claude"
  git -C "$T/repo" init -q
  if [ -n "$1" ]; then printf "$1" > "$T/repo/$S"; cp "$T/repo/$S" "$T/orig.json"; fi
  (cd "$T/repo" && bash "$KIT/project-init.sh" --yes >/dev/null 2>&1)
}
valid() { jq -e '.sandbox.filesystem.denyWrite | length == 5' "$T/repo/$S" >/dev/null; }
changed() { diff "$T/orig.json" "$T/repo/$S" | grep -c '^<' || true; }   # owner lines changed or removed
rerun_same() { cp "$T/repo/$S" "$T/after.json"; (cd "$T/repo" && bash "$KIT/project-init.sh" --yes >/dev/null 2>&1); cmp -s "$T/after.json" "$T/repo/$S"; }

init_repo '{\n    "hooks": {\n        "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "x" } ] } ]\n    },\n    "permissions": { "deny": ["Read(./.env)"] }\n}\n'
valid && [ "$(changed)" = 1 ] && grep -qF '        "PreToolUse": [ { "matcher": "Bash"' "$T/repo/$S" \
  && ok "4 spaces, compact arrays: owner lines kept, one comma added" || no "4 spaces ($(changed) lines changed)"
grep -q '^    "sandbox": {$' "$T/repo/$S" && ok "sandbox block in the file's indent" || no "sandbox indent"
rerun_same && ok "rerun: no change" || no "rerun changed the file"

init_repo '{\n\t"env": {"A": "1"}\n}\n'
valid && [ "$(changed)" = 1 ] && grep -q "^$(printf '\t')\"sandbox\": {$" "$T/repo/$S" && ok "tab indent kept" || no "tab indent"

init_repo '{}\n'
valid && ok "empty object" || no "empty object"

init_repo '{\n  "env": {"A": "1"}\n}'
valid && grep -qF '  "env": {"A": "1"},' "$T/repo/$S" && ok "no trailing newline" || no "no trailing newline"

init_repo '{\n    "sandbox": { "network": { "allowedDomains": ["x.com"] } },\n    "env": {"A": "1"}\n}\n'
valid && jq -e '.sandbox.network.allowedDomains == ["x.com"] and .env.A == "1"' "$T/repo/$S" >/dev/null \
  && grep -q '^    "env": {$' "$T/repo/$S" && ok "sandbox already there: merged, file's indent kept" || no "existing sandbox"

init_repo ''
valid && ok "no settings file: created" || no "new file"

exit "$fails"
