#!/usr/bin/env bash
# Usage: tests/settings-merge-test.sh <kit dir>
# settings merge test: temp HOME, v4 settings with the sandbox (decision 31 migration) and user rules
set -euo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$1"; T="$(mktemp -d)"; export HOME="$T" XDG_CONFIG_HOME="$T/.config"; unset CLAUDE_CONFIG_DIR   # CI runners set XDG_CONFIG_HOME: keep the marker file in the temp home
mkdir -p "$T/.claude"; s="$T/.claude/settings.json"
cat > "$s" <<'J'
{"env":{"MY":"1","PONYTAIL_QUIET_STARTUP":"0"},
 "permissions":{"deny":["Bash(*--no-verify*)","Bash(curl *)","Read(~/.ssh/**)","mcp__plugin_graphify_graphify"],"ask":["Bash(git reset --hard*)","Bash(gh release *)","Bash(docker *)"],"allow":["Bash(git *)","Bash(gh *)","Bash(npm test)"]},
 "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"/home/u/.local/bin/agent-guard"}]},{"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude"}]},{"matcher":"Agent|Workflow|Bash|ExitPlanMode|mcp__ccd_session__start_session","hooks":[{"type":"command","command":"\"$HOME/.local/bin/agent-context-nudge\"","timeout":10}]}],"PostToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"my-post-hook"}]},{"matcher":"AskUserQuestion","hooks":[{"type":"command","command":"\"$HOME/.local/bin/agent-context-nudge\"","timeout":5}]}]},
 "sandbox":{"enabled":true,"failIfUnavailable":true,"autoAllowBashIfSandboxed":true,"allowUnsandboxedCommands":false,
   "excludedCommands":["git push *","gh *","docker *"],"filesystem":{"allowWrite":["~/.npm","~/.cache"]},
   "network":{"allowedDomains":["github.com","example.com"]},
   "credentials":{"envVars":[{"name":"GH_TOKEN","mode":"deny"},{"name":"FORGEJO_TOKEN","mode":"deny"},{"name":"MY_TOKEN","mode":"mask","injectHosts":["api.example.com"]}]}}}
J
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh"
merge_settings "$s" >/dev/null; cp "$s" "$T/1.json"
merge_settings "$s" >/dev/null
fails=0
cmp -s "$s" "$T/1.json" && echo "PASS idempotent" || { echo "FAIL not idempotent"; fails=1; diff <(jq -S . "$T/1.json") <(jq -S . "$s"); }
chk() { if jq -e "$2" "$s" >/dev/null; then echo "PASS $1"; else echo "FAIL $1"; fails=1; fi; }
chk "all Bash allowed"        '.permissions.allow | index(["Bash"]) != null'
chk "old git/gh allows gone"  '(.permissions.allow | index(["Bash(git *)"])) == null and (.permissions.allow | index(["Bash(gh *)"])) == null'
chk "user allow kept"         '.permissions.allow | index(["Bash(npm test)"]) != null'
chk "kit Bash deny gone"      '(.permissions.deny | index(["Bash(*--no-verify*)"])) == null'
chk "user Bash deny kept"     '.permissions.deny | index(["Bash(curl *)"]) != null'
chk "Read deny kept"          '.permissions.deny | index(["Read(~/.ssh/**)"]) != null'
chk "kit asks gone"           '(.permissions.ask | index(["Bash(gh release *)"])) == null and (.permissions.ask | index(["Bash(git reset --hard*)"])) == null'
chk "user ask kept"           '.permissions.ask | index(["Bash(docker *)"]) != null'
chk "agent-guard hook gone"   '[.hooks.PreToolUse[].hooks[].command | select(contains("agent-guard"))] | length == 0'
RTK=$(printf '"%s" hook claude' '$HOME/.local/share/agent-stack/rtk-hook/rtk'); export RTK
chk "old plain rtk hook replaced by the wrapper, once" '[.hooks.PreToolUse[] | select(.hooks[].command | test("rtk\"? hook claude"))] == [{"matcher":"Bash","hooks":[{"type":"command","command":env.RTK}]}]'
chk "CPU gate once on agents and commands" '[.hooks.PreToolUse[] | select(.hooks[].command | contains("bin/agent-cpu-gate"))] | length == 1 and .[0].matcher == "Agent|Workflow|Bash" and .[0].hooks[0].timeout == 3600'
chk "CPU gate once on prompts" '[.hooks.UserPromptSubmit[] | select(.hooks[].command | contains("bin/agent-cpu-gate"))] | length == 1 and .[0].hooks[0].timeout == 30'
chk "secret guard hook once, Bash only" '[.hooks.PreToolUse[] | select(.hooks[].command | contains("bin/agent-secret-guard"))] | length == 1 and .[0].matcher == "Bash" and .[0].hooks[0].timeout == 10 and (.[0].hooks[0] | has("async") | not)'
chk "graphify reminders (decision 56): search, read, compact, once each after 2 merges" '[.hooks.PreToolUse[], .hooks.SessionStart[] | select(.hooks[0].command | contains("graphify\" hook-guard")) | [.matcher, (.hooks[0].command | split(" ") | last), .hooks[0].timeout]] == [["Bash|Grep","search",10],["Read|Glob","read",10],["compact","compact",10]]'
chk "graphify MCP deny rule removed with the plugin" '(.permissions.deny | index("mcp__plugin_graphify_graphify")) == null'
chk "MAIN hook once"        '[.hooks.SessionStart[].hooks[].command | select(contains("MAIN.md"))] | length == 1'
chk "hiccup hooks: 3, async"  '[.hooks[][].hooks[] | select(.command | contains("bin/agent-hiccups")) | select(.async == true)] | length == 3'
chk "context nudge hook once, not async" '[.hooks.UserPromptSubmit[] | select(.hooks[].command | contains("bin/agent-context-nudge"))] | length == 1 and .[0].hooks[0].timeout == 5 and (.[0].hooks[0] | has("async") | not)'
chk "context nudge on every tool call, once after 2 merges" '[.hooks.PostToolUse[] | select(.hooks[].command | contains("bin/agent-context-nudge"))] | length == 1 and .[0].matcher == "*" and .[0].hooks[0].timeout == 5'
chk "context gate and worktree list: nudge once before dispatch, Bash, edits, plan approval and session start, old matcher replaced" '[.hooks.PreToolUse[] | select(.hooks[].command | contains("bin/agent-context-nudge"))] | length == 1 and .[0].matcher == "Agent|Workflow|Bash|Edit|Write|ExitPlanMode|mcp__ccd_session__start_session" and .[0].hooks[0].timeout == 10 and (.[0].hooks[0] | has("async") | not)'
chk "own PostToolUse hook kept" '[.hooks.PostToolUse[].hooks[].command] | index("my-post-hook") != null'
chk "hiccup wait matcher"    '.hooks.Notification[0].matcher == "permission_prompt|idle_prompt"'
chk "sandbox scalars gone"    '.sandbox | has("enabled") or has("failIfUnavailable") or has("autoAllowBashIfSandboxed") or has("allowUnsandboxedCommands") | not'
chk "kit excluded gone, own kept" '.sandbox.excludedCommands == ["docker *"]'
chk "kit allowWrite gone"     '.sandbox | has("filesystem") | not'
chk "kit domain gone, own kept" '.sandbox.network.allowedDomains == ["example.com"]'
chk "kit env denies gone, own mask kept" '.sandbox.credentials.envVars == [{"name":"MY_TOKEN","mode":"mask","injectHosts":["api.example.com"]}]'
chk "env merged"              '.env.MY == "1" and .env.PONYTAIL_MAP == "0"'
chk "own env value kept"      '.env.PONYTAIL_QUIET_STARTUP == "0"'
# a rule the owner adds back after the one-time migration stays
jq '.permissions.ask += ["Bash(gh release *)"] | .permissions.deny += ["Bash(*--no-verify*)"]' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
merge_settings "$s" >/dev/null
chk "own ask kept after migration"  '.permissions.ask | index(["Bash(gh release *)"]) != null'
chk "own deny kept after migration" '.permissions.deny | index(["Bash(*--no-verify*)"]) != null'
chk "deny no dup"             '(.permissions.deny | length) == (.permissions.deny | unique | length)'
chk "permission mode is not set here (lib/bootstrap-mode.sh does)" '.permissions | has("defaultMode") | not'
chk "auto-compact window when unset" '.autoCompactWindow == 800000'
jq '.permissions.defaultMode = "default" | .autoCompactWindow = 200000' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
merge_settings "$s" >/dev/null
chk "own permission mode kept" '.permissions.defaultMode == "default"'
chk "own auto-compact window kept" '.autoCompactWindow == 200000'
# decision 53: the old kit default 400000 moves to 800000 once (no marker yet); a 400000 set later is the owner's
rm -f "$HOME/.config/agent-stack/compact-800k"; jq '.autoCompactWindow = 400000' "$s" > "$s.tmp" && mv "$s.tmp" "$s"; merge_settings "$s" >/dev/null
chk "old kit default 400000 moves to 800000 once" '.autoCompactWindow == 800000'
jq '.autoCompactWindow = 400000' "$s" > "$s.tmp" && mv "$s.tmp" "$s"; merge_settings "$s" >/dev/null
chk "a 400000 set after the move is kept" '.autoCompactWindow == 400000'
jq '.autoCompactWindow = 200000' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
# a kit-only sandbox block goes away completely; a fresh file gets no sandbox
s2="$T/2.json"; s="$s2"
echo '{"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true,"excludedCommands":["gh *"],"network":{"allowedDomains":["github.com"]}},"permissions":{"ask":["Bash(gh release *)"]}}' > "$s2"
merge_settings "$s2" >/dev/null
chk "kit-only sandbox removed" 'has("sandbox") | not'
chk "empty ask removed"        '.permissions | has("ask") | not'
echo '{}' > "$s2"; merge_settings "$s2" >/dev/null
chk "fresh: no sandbox, Bash allowed, only the kit's CPU gate, Bash guards, call cap and graphify reminders in PreToolUse" '(has("sandbox") | not) and (.permissions.allow == ["Bash"]) and ([.hooks.PreToolUse[].matcher] == ["Agent|Workflow|Bash", "Bash", "*", "Bash|Grep", "Read|Glob", "Agent|Workflow|Bash|Edit|Write|ExitPlanMode|mcp__ccd_session__start_session"])'
chk "call cap hook once, every tool" '[.hooks.PreToolUse[] | select(.hooks[].command | contains("bin/agent-call-cap"))] | length == 1 and .[0].matcher == "*" and .[0].hooks[0].timeout == 5'
jq '.env.AGENT_CPU_MAX = "80"' "$s2" > "$s2.tmp" && mv "$s2.tmp" "$s2"; merge_settings "$s2" >/dev/null
chk "own AGENT_CPU_MAX kept" '.env.AGENT_CPU_MAX == "80"'
jq '.hooks.PreToolUse = [{"matcher":"Agent","hooks":[{"type":"command","command":"\"$HOME/.local/bin/agent-cpu-gate\" hook","timeout":60}]}]' "$s2" > "$s2.tmp" && mv "$s2.tmp" "$s2"; merge_settings "$s2" >/dev/null
chk "old Agent-only CPU gate replaced" '[.hooks.PreToolUse[] | select(.hooks[].command | contains("bin/agent-cpu-gate")) | .matcher] == ["Agent|Workflow|Bash"]'
# an older setup left the rtk hook twice (own path or env prefix): the first stays, a hook beside the second too
echo '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"X=1 rtk hook claude"}]},{"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude"},{"type":"command","command":"my-pre-hook"}]},{"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude"}]}]}}' > "$s2"
merge_settings "$s2" >/dev/null
chk "rtk hook twice: only the first kept, own hook kept" '[.hooks.PreToolUse[].hooks[].command | select(test("rtk\"? hook claude|my-pre-hook"))] == ["X=1 " + env.RTK, "my-pre-hook"]'
echo '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude","timeout":9},{"type":"command","command":"my-pre-hook"},{"type":"command","command":"rtk hook claude"}]}]}}' > "$s2"
jq --arg c "$RTK" '.hooks.PreToolUse += [{matcher:"Bash",hooks:[{type:"command",command:$c}]}]' "$s2" > "$s2.tmp" && mv "$s2.tmp" "$s2"; merge_settings "$s2" >/dev/null
chk "rtk hook twice in one entry, and a plain one beside the wrapper: one wrapper, own timeout kept" '[.hooks.PreToolUse[].hooks[] | select(.command | test("rtk\"? hook claude|my-pre-hook")) | [.command, .timeout]] == [[env.RTK, 9], ["my-pre-hook", null]]'
# a command that only names the rtk hook is the user's: it stays and is not the first rtk hook
jq -n '{hooks:{PreToolUse:[["mine --note \"rtk hook claude\"","rtk hook claude-code-guard.sh"],["/opt/bin/rtk hook claude"],["rtk hook claude && my-audit"],["A=1 B=2 rtk hook claude"]] | map({matcher:"Bash",hooks:map({type:"command",command:.})})}}' > "$s2"
merge_settings "$s2" >/dev/null
chk "rtk hook only named: kept" '[.hooks.PreToolUse[].hooks[].command | select(test("rtk\"? hook claude"))] == ["mine --note \"rtk hook claude\"", "rtk hook claude-code-guard.sh", env.RTK, "rtk hook claude && my-audit"]'
# opt out: WITH_HICCUP_HOOKS=0 removes the kit hiccup hooks and keeps a user Notification hook
echo '{"hooks":{"Notification":[{"matcher":"","hooks":[{"type":"command","command":"notify-send x"}]}]}}' > "$s2"
merge_settings "$s2" >/dev/null
chk "user Notification hook kept beside the kit one" '(.hooks.Notification | length) == 2'
WITH_HICCUP_HOOKS=0 merge_settings "$s2" >/dev/null
chk "opt out: hiccup hooks gone"  '([.hooks[][].hooks[] | select(.command | contains("agent-hiccups"))] | length) == 0 and (.hooks | has("StopFailure") | not)'
chk "opt out: user hook kept"     '.hooks.Notification[0].hooks[0].command == "notify-send x"'
# the rtk hook link where a real folder is: repaired when it holds only an earlier install's link, never when it holds files
l="$HOME/.local/share/agent-stack/rtk-hook/rtk"; mkdir -p "$l"; ln -s x "$l/agent-rtk-hook"
(link_rtk_hook) >/dev/null 2>&1 || true
if [ "$(readlink "$l")" = "$BIN_DIR/agent-rtk-hook" ]; then echo "PASS rtk hook link: leftover folder repaired"; else echo "FAIL rtk hook link: leftover folder"; fails=1; fi
rm -rf "$l"; mkdir "$l"; echo mine > "$l/f"; rc=0
out="$( (link_rtk_hook) 2>&1)" || rc=$?
if [ "$rc" != 0 ] && [ "$(cat "$l/f")" = mine ] && grep -q 'holds files' <<<"$out"; then echo "PASS rtk hook link: folder with files kept, install fails"
else echo "FAIL rtk hook link: folder with files (rc $rc) $out"; fails=1; fi
rm -rf "$T"
[ "$fails" -eq 0 ]
