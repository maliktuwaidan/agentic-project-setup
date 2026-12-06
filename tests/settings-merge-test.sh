#!/usr/bin/env bash
# Usage: tests/settings-merge-test.sh <kit dir>
# settings merge test: temp HOME, old v4 settings with user rules
set -euo pipefail
KIT="$1"; T="$(mktemp -d)"; export HOME="$T"; unset CLAUDE_CONFIG_DIR
mkdir -p "$T/.claude"; s="$T/.claude/settings.json"
cat > "$s" <<'J'
{"env":{"MY":"1","PONYTAIL_QUIET_STARTUP":"0"},
 "permissions":{"deny":["Bash(*--no-verify*)","Bash(curl *)"],"ask":["Bash(git reset --hard*)","Bash(git push * main)","Bash(docker *)","Bash(gh release *)"],"allow":["Bash(npm test)"]},
 "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude"}]}]},
 "sandbox":{"excludedCommands":["docker *"],"network":{"allowedDomains":["example.com"]},"credentials":{"envVars":[{"name":"GH_TOKEN","mode":"mask","injectHosts":["api.github.com"]}]}}}
J
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh"
merge_settings "$s" >/dev/null; cp "$s" "$T/1.json"
merge_settings "$s" >/dev/null
fails=0
cmp -s "$s" "$T/1.json" && echo "PASS idempotent" || { echo "FAIL not idempotent"; fails=1; diff <(jq -S . "$T/1.json") <(jq -S . "$s"); }
chk() { if jq -e "$2" "$s" >/dev/null; then echo "PASS $1"; else echo "FAIL $1"; fails=1; fi; }
chk "user deny kept"        '.permissions.deny | index(["Bash(curl *)"]) != null'
chk "user ask kept"         '.permissions.ask | index(["Bash(docker *)"]) != null'
chk "retired asks gone"     '(.permissions.ask | index(["Bash(git reset --hard*)"])) == null and (.permissions.ask | index(["Bash(git push * main)"])) == null'
chk "git allowed"           '.permissions.allow | index(["Bash(git *)"]) != null'
chk "user allow kept"       '.permissions.allow | index(["Bash(npm test)"]) != null'
chk "guard first, rtk kept" '.hooks.PreToolUse[0].hooks[0].command | endswith("agent-guard")' 
chk "rtk hook kept"         '[.hooks.PreToolUse[].hooks[].command] | index("rtk hook claude") != null'
chk "MAIN hook once"        '[.hooks.SessionStart[].hooks[].command | select(contains("MAIN.md"))] | length == 1'
chk "sandbox scalars"       '.sandbox.enabled and .sandbox.autoAllowBashIfSandboxed and (.sandbox.allowUnsandboxedCommands == false) and .sandbox.failIfUnavailable'
chk "user excluded kept"    '.sandbox.excludedCommands | index(["docker *"]) != null'
chk "gh excluded"           '.sandbox.excludedCommands | index(["gh *"]) != null'
chk "user domain kept"      '.sandbox.network.allowedDomains | index(["example.com"]) != null'
chk "user GH_TOKEN mask kept" '[.sandbox.credentials.envVars[] | select(.name=="GH_TOKEN")] | length == 1 and .[0].mode == "mask"'
chk "FORGEJO_TOKEN denied"  'any(.sandbox.credentials.envVars[]; .name=="FORGEJO_TOKEN" and .mode=="deny")'
chk "env merged"            '.env.MY == "1" and .env.PONYTAIL_MAP == "0"'
chk "own env value kept"    '.env.PONYTAIL_QUIET_STARTUP == "0"'
# an ask the owner adds back after the one-time migration stays
jq '.permissions.ask += ["Bash(git push * main)"]' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
merge_settings "$s" >/dev/null
chk "own ask kept after migration" '.permissions.ask | index(["Bash(git push * main)"]) != null'
chk "valid ask/deny no dup" '(.permissions.deny | length) == (.permissions.deny | unique | length)'
chk "auto mode when unset"   '.permissions.defaultMode == "auto"'
jq '.permissions.defaultMode = "default"' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
merge_settings "$s" >/dev/null
chk "own permission mode kept" '.permissions.defaultMode == "default"'
rm -rf "$T"
[ "$fails" -eq 0 ]
