#!/usr/bin/env bash
# agent-stack bootstrap part: permissions, token env, settings merge, config. Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

# ---------- permissions (no sandbox: every Bash command runs with no prompt) ----------
# Owner choice 2026-12-07 (decision 31): no Bash sandbox, no Bash deny or ask rules, no agent-guard hook.
# Read and Edit deny rules stay: they stop the Read and Edit tools. Decision 45: agent-secret-guard denies Bash
# commands that name a Read()-denied path (rtk's hook auto-allows a rewritten `cat`, which skips Claude Code's check).
PERM_DENY='[
  "Read(**/.env)",
  "Read(**/.env.*)",
  "Read(!**/.env.example)",
  "Edit(**/.env)",
  "Edit(**/.env.*)",
  "Edit(!**/.env.example)",
  "Read(**/*.pem)",
  "Read(**/*.key)",
  "Read(~/.ssh/**)",
  "Read(~/.config/gh/**)",
  "Read(~/.config/fnox/**)",
  "Read(~/.config/agent-stack/secrets/**)",
  "Read(~/.config/agent-stack/mcp-share/**)",
  "Read(~/.claude/.credentials.json)",
  "Read(~/.config/forge/**)",
  "Edit(~/.config/forge/**)",
  "Edit(~/.ssh/**)",
  "Edit(~/.config/gh/**)",
  "Edit(~/.config/fnox/**)",
  "Edit(~/.config/agent-stack/**)",
  "Edit(~/.config/systemd/**)",
  "Edit(~/.claude/settings.json)",
  "Edit(~/.local/bin/**)",
  "Edit(~/.gitconfig)",
  "Edit(~/.config/git/**)",
  "Edit(**/.git/hooks/**)",
  "Edit(**/.git/config)",
  "Edit(**/.claude/settings.json)",
  "Edit(**/.claude/settings.local.json)",
  "Edit(**/.mcp.json)",
  "Edit(**/.file-size-baseline)",
  "Edit(~/.local/share/agent-stack/**)"
]'
PERM_ALLOW='["Bash"]'

# ---------- retired by decision 31: removed once from settings.json on update ----------
RETIRED_DENY='[
  "Bash(*--no-verify*)", "Bash(*LEFTHOOK=0*)",
  "Bash(git push *--force*)", "Bash(git push -f *)", "Bash(git push * -f)", "Bash(git push * -f *)",
  "Bash(fnox)", "Bash(fnox *)",
  "Bash(*agent-secrets init*)", "Bash(*agent-secrets set *)", "Bash(*agent-secrets rm *)",
  "Bash(*agent-secrets remove *)", "Bash(*agent-secrets allow *)", "Bash(*agent-secrets revoke *)",
  "Bash(*git config *)", "Bash(*git -c *)", "Bash(*gh auth token*)", "Bash(*--show-token*)"
]'
RETIRED_ALLOW='[
  "Bash(git *)", "Bash(gh *)",
  "Bash(agent-secrets run *)", "Bash(agent-secrets list*)", "Bash(agent-secrets ls*)",
  "Bash(agent-secrets doctor*)", "Bash(agent-secrets ci-check*)",
  "Bash(agent-lessons status*)", "Bash(agent-lessons stack-sync*)", "Bash(agent-lessons check-push*)"
]'
RETIRED_ASK='[
  "Bash(rm -rf /*)", "Bash(rm -rf ~*)", "Bash(gh release *)", "Bash(gh repo delete *)",
  "Bash(git reset --hard*)", "Bash(git clean -f*)", "Bash(git push * main)", "Bash(git push * master)"
]'
# The kit's old sandbox values; your own entries stay.
RETIRED_SANDBOX='{
  "excludedCommands": [
    "git push *", "git fetch *", "git pull *", "git clone *", "git ls-remote *",
    "rtk git push *", "rtk git fetch *", "rtk git pull *", "rtk git clone *", "rtk git ls-remote *",
    "gh *", "rtk gh *", "agent-secrets *", "agent-lessons *"
  ],
  "allowWrite": ["~/.npm", "~/.cache", "~/.local/share/rtk"],
  "allowedDomains": [
    "github.com", "*.github.com", "*.githubusercontent.com",
    "registry.npmjs.org", "pypi.org", "files.pythonhosted.org",
    "crates.io", "*.crates.io", "proxy.golang.org", "sum.golang.org"
  ],
  "envDeny": ["GH_TOKEN", "GITHUB_TOKEN", "FORGEJO_TOKEN", "ANTHROPIC_API_KEY", "FNOX_AGE_KEY", "OP_SERVICE_ACCOUNT_TOKEN"]
}'

# ---------- token settings ----------
# PONYTAIL_MAP=0: graphify is the code map (ponytail's own: ~600 tok per session).
# PONYTAIL_SUBAGENT_MATCHER: no ponytail rules (~830 tok) for read-only subagents.
# GRAPHIFY_HOOK_NUDGE_CAP=1: the rules already say it; one reminder is enough.
ENV_ADD='{
  "PONYTAIL_QUIET_STARTUP": "1",
  "PONYTAIL_MAP": "0",
  "PONYTAIL_SUBAGENT_MATCHER": "^(?!(explore|plan|statusline-setup|claude-code-guide)$)",
  "GRAPHIFY_HOOK_NUDGE_CAP": "1",
  "RTK_TELEMETRY_DISABLED": "1"
}'
MAIN_HOOK_CMD='cat "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/agent-stack/MAIN.md"'
# agent-hiccups: only signals the transcript lacks (owner waits, API error type, denial reason). async: no model tokens, no wait.
HICCUP_HOOK_CMD='"$HOME/.local/bin/agent-hiccups" record'
# agent-cpu-gate: new subagents, workflows and shell commands wait in one machine-wide queue while the server is over
# 60% CPU or 70% memory (decision 49; AGENT_CPU_MAX, AGENT_MEM_MAX, AGENT_CPU_WAIT in env). The first message of a
# conversation is never held: over a limit it gets one line of context (decision 51).
CPU_HOOK_CMD='"$HOME/.local/bin/agent-cpu-gate" hook'
# agent-context-nudge: UserPromptSubmit, adds one line over AGENT_CONTEXT_NUDGE tokens (default 200000) and one on a typed /goal prompt (AGENT_GOAL_NUDGE);
# PostToolUse on every tool: the same line on a question's answer, a detach line on a session start, else one line per 50k past the limit.
# PreToolUse: over AGENT_CONTEXT_GATE (250000) refuses agents, ships and edits, over AGENT_CONTEXT_PLAN (100000) ExitPlanMode once; lists worktrees. Not async: the model needs its stdout.
NUDGE_HOOK_CMD='"$HOME/.local/bin/agent-context-nudge"'
# agent-secret-guard: PreToolUse on Bash, denies a shell read of a Read()-denied path (decision 45; AGENT_SECRET_GUARD=0 off).
GUARD_HOOK_CMD='"$HOME/.local/bin/agent-secret-guard"'
# agent-wait-guard: PreToolUse, Bash: denies pkill -f, killall and pgrep -f in a loop; main only: polling waits, background calls hiding a failure (AGENT_WAIT_GUARD=0 off).
WAIT_HOOK_CMD='"$HOME/.local/bin/agent-wait-guard"'
# agent-call-cap: PreToolUse on every tool, denies a subagent's calls after AGENT_CALL_CAP (default 40, 0 = off); the main session is not counted.
CAP_HOOK_CMD='"$HOME/.local/bin/agent-call-cap"'
# graphify reminders (decision 56): the 3 hooks its plugin had, run by the pinned CLI. The plugin's MCP deny rule goes with it.
GFY_HOOK_CMD='"$HOME/.local/bin/graphify" hook-guard'

# ---------- settings merge (keeps the user's own entries) ----------
merge_settings() { # merge_settings <settings.json>
  local s="$1" moved="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/compact-800k" mig=1
  [ -f "$s" ] || echo '{}' > "$s"
  backup "$s"
  [ ! -e "$moved" ] || mig=0   # decision 53: the old kit default 400000 moves to 800000 once; later a 400000 is yours
  jq --argjson deny "$PERM_DENY" --argjson allow "$PERM_ALLOW" \
     --argjson rdeny "$RETIRED_DENY" --argjson rallow "$RETIRED_ALLOW" --argjson rask "$RETIRED_ASK" \
     --argjson rsb "$RETIRED_SANDBOX" --arg main "$MAIN_HOOK_CMD" --argjson ENV_ADD "$ENV_ADD" \
     --arg hk "$HICCUP_HOOK_CMD" --arg hon "${WITH_HICCUP_HOOKS:-1}" --arg cpu "$CPU_HOOK_CMD" --arg nudge "$NUDGE_HOOK_CMD" \
     --arg guard "$GUARD_HOOK_CMD" --arg wait "$WAIT_HOOK_CMD" --arg cap "$CAP_HOOK_CMD" --arg mig "$mig" --arg gfy "$GFY_HOOK_CMD" '
    def rtk: "\(.command)" | test("^(\\w+=[^\\s;&|(`]* )*([^\\s;&|(`]*/)?rtk hook claude$");
    def ounion($a; $b): reduce $b[] as $x ($a; if index([$x]) then . else . + [$x] end);
    def nohook($h; $needle): ($h // []) | map(select((.hooks // []) | map(.command // "") | any(contains($needle)) | not));
    def gfy($m; $k): {"matcher":$m,"hooks":[{"type":"command","command":($gfy + " " + $k),"timeout":10}]};
    def prune: if type == "object" then (map_values(prune) | with_entries(select(.value != [] and .value != {}))) else . end;
    # one-time migration (decision 31): the run that adds "Bash" to allow removes the retired rules and the
    # kit sandbox values; a rule or sandbox entry you add back later stays
    (((.permissions.allow // []) | index(["Bash"])) == null) as $migrate
    | {"type":"command","command":$cpu,"timeout":3600,"statusMessage":"Checking CPU and memory, or waiting in the start queue"} as $gate
    | .env = ($ENV_ADD + (.env // {}))
    | .hooks = (.hooks // {})
    | .hooks.SessionStart = (nohook(nohook(.hooks.SessionStart; "agent-stack/MAIN.md"); "graphify\" hook-guard")
        + [{"matcher":"startup|clear|compact","hooks":[{"type":"command","command":$main}]}, gfy("compact"; "compact")])
    | reduce (["Notification", "permission_prompt|idle_prompt"], ["StopFailure", ""], ["PermissionDenied", ""]) as $e (.;
        .hooks[$e[0]] = (nohook(.hooks[$e[0]]; "bin/agent-hiccups")
          + (if $hon == "1" then [{"matcher": $e[1], "hooks": [{"type": "command", "command": $hk, "async": true, "timeout": 10}]}] else [] end))
        | if .hooks[$e[0]] == [] then del(.hooks[$e[0]]) else . end)
    | .hooks.PreToolUse = (nohook(nohook(nohook(nohook(nohook(nohook(nohook(.hooks.PreToolUse; "agent-guard"); "bin/agent-cpu-gate"); "bin/agent-secret-guard"); "bin/agent-wait-guard"); "bin/agent-call-cap"); "graphify\" hook-guard"); "bin/agent-context-nudge")
        + [{"matcher":"Agent|Workflow|Bash","hooks":[$gate]},
           {"matcher":"Bash","hooks":[{"type":"command","command":$guard,"timeout":10},{"type":"command","command":$wait,"timeout":10}]},
           {"matcher":"*","hooks":[{"type":"command","command":$cap,"timeout":5}]},
           gfy("Bash|Grep"; "search"), gfy("Read|Glob"; "read"),
           {"matcher":"Agent|Workflow|Bash|Edit|Write|ExitPlanMode|mcp__ccd_session__start_session","hooks":[{"type":"command","command":$nudge,"timeout":10}]}])
    # one rtk hook
    | .hooks.PreToolUse |= (reduce .[] as $e ([]; . + [if any(.[].hooks[]?; rtk) then $e | .hooks |= map(select(rtk | not)) else $e end]) | map(select(.hooks != [])))
    | .hooks.UserPromptSubmit = (nohook(nohook(.hooks.UserPromptSubmit; "bin/agent-context-nudge"); "bin/agent-cpu-gate")
        + [{"hooks":[{"type":"command","command":$cpu,"timeout":30}]}, {"hooks":[{"type":"command","command":$nudge,"timeout":5}]}])
    | .hooks.PostToolUse = (nohook(.hooks.PostToolUse; "bin/agent-context-nudge")
        + [{"matcher":"*","hooks":[{"type":"command","command":$nudge,"timeout":5}]}])
    | .permissions = (.permissions // {})
    | if $migrate then
        .permissions.deny  = ((.permissions.deny  // []) - $rdeny)
        | .permissions.allow = ((.permissions.allow // []) - $rallow)
        | .permissions.ask   = ((.permissions.ask   // []) - $rask)
        | if .permissions.ask == [] then del(.permissions.ask) else . end
        | if has("sandbox") then
            .sandbox |= (del(.enabled, .failIfUnavailable, .autoAllowBashIfSandboxed, .allowUnsandboxedCommands)
              | if has("excludedCommands") then .excludedCommands -= $rsb.excludedCommands else . end
              | if .filesystem.allowWrite then .filesystem.allowWrite -= $rsb.allowWrite else . end
              | if .network.allowedDomains then .network.allowedDomains -= $rsb.allowedDomains else . end
              | if .credentials.envVars then .credentials.envVars |= map(select(
                  (.mode == "deny" and (.name as $n | $rsb.envDeny | index($n)) != null) | not)) else . end
              | prune)
          | if .sandbox == {} then del(.sandbox) else . end
          else . end
      else . end
    | .permissions.deny  = (ounion(.permissions.deny  // []; $deny) - ["mcp__plugin_graphify_graphify"])
    | .permissions.allow = ounion(.permissions.allow // []; $allow)
    # auto mode for the other tools, only when you set none (yours wins).
    | .permissions.defaultMode = (.permissions.defaultMode // "auto")
    # auto-compact window 800000 (decision 53), only when you set none or still have the old default.
    | .autoCompactWindow = (if .autoCompactWindow == null or ($mig == "1" and .autoCompactWindow == 400000) then 800000 else .autoCompactWindow end)
  ' "$s" > "$s.tmp"
  mv "$s.tmp" "$s"
  { mkdir -p "${moved%/*}" && : > "$moved"; } 2>/dev/null || true
}

# ---------- core rules: kit block in ~/.claude/CLAUDE.md, your own lines kept ----------
# The kit text runs from "<!-- agent-stack core ..." to "<!-- agent-stack: end -->"; text before and after it is yours.
# An older kit copy (no end marker) ended at its "@RTK.md" line; a CLAUDE.md from before the kit is all yours.
install_core_rules() { # install_core_rules <CLAUDE.md> <kit 03-CLAUDE.md>
  local f="$1" kit="$2" before="" after="" tmp
  if [ -f "$f" ]; then
    if grep -q '^<!-- agent-stack: end -->' "$f"; then
      before="$(awk '/^<!-- agent-stack/{exit} {print}' "$f")"
      after="$(awk 'k{print} /^<!-- agent-stack: end -->/{k=1}' "$f")"
    elif head -n 1 "$f" | grep -q '^<!-- agent-stack'; then
      after="$(awk 'k{print} /^@RTK\.md$/{k=1}' "$f")"
    else
      after="$(cat "$f")"
    fi
  fi
  tmp="$(mktemp)"
  { [ -z "$before" ] || printf '%s\n' "$before"; cat "$kit"; [ -z "$after" ] || printf '%s\n' "$after"; } > "$tmp"
  # no cmp: diffutils is missing on some minimal images (Tumbleweed, Amazon Linux 2023)
  if [ -f "$f" ] && [ "$(<"$tmp")" = "$(<"$f")" ]; then rm -f "$tmp"; return 0; fi
  backup "$f"
  chmod 644 "$tmp"; mv "$tmp" "$f"
  [ -z "$before$after" ] || log "kept your own lines in $f (outside the agent-stack block)"
}

# ---------- config ----------
install_config() {
  mkdir -p "$CLAUDE_DIR"
  install_core_rules "$CLAUDE_DIR/CLAUDE.md" "$HERE/03-CLAUDE.md"
  mkdir -p "$CLAUDE_DIR/agent-stack"
  cp "$HERE/03b-MAIN.md" "$CLAUDE_DIR/agent-stack/MAIN.md"
  cp "$HERE/03c-ICM.md" "$CLAUDE_DIR/agent-stack/ICM.md"  # read on demand (MAIN.md 2.8)
  cp "$HERE/03d-DETAIL.md" "$CLAUDE_DIR/agent-stack/DETAIL.md"  # read on demand (MAIN.md `DETAIL` N pointers)
  log "wrote $CLAUDE_DIR/CLAUDE.md (core, all agents) and agent-stack/MAIN.md (main session only)"

  # RTK hook + RTK.md (CLAUDE.md already carries @RTK.md)
  RTK_TELEMETRY_DISABLED=1 rtk init -g --auto-patch </dev/null

  # secrets store: agent-secrets and its parts copied together (like agent-project-init), then linked.
  # agent-guard is retired (decision 31): remove the old copy.
  local sd="$HOME/.local/share/agent-stack/secrets"
  rm -rf "${sd:?}"; mkdir -p "$sd/lib"
  install -m 755 "$HERE/secrets.sh" "$sd/secrets.sh"
  install -m 644 "$HERE"/lib/secrets-*.sh "$sd/lib/"
  ln -sfn "$sd/secrets.sh" "$BIN_DIR/agent-secrets"
  rm -f "$BIN_DIR/agent-guard"
  "$BIN_DIR/agent-secrets" init
  mkdir -p "$HOME/.ssh" "$HOME/.config/gh" && chmod 700 "$HOME/.ssh"

  # settings.json: ordered union keeps "!" carve-outs after their rules.
  merge_settings "$CLAUDE_DIR/settings.json"; add_shot_guard "$CLAUDE_DIR/settings.json"
  log "merged env, hooks and permissions (all Bash allowed, no sandbox) into $CLAUDE_DIR/settings.json"

  # ponytail default level
  local p="$HOME/.config/ponytail/config.json"
  mkdir -p "$(dirname "$p")"
  [ -f "$p" ] || echo '{}' > "$p"
  jq 'if has("defaultMode") then . else .defaultMode = "full" end' "$p" > "$p.tmp" && mv "$p.tmp" "$p"   # yours wins

  # i-have-adhd: compact rules in MAIN.md (default) or the full skill every session; changed only when ADHD_MODE is given
  case "$ADHD_MODE" in
    full) touch "$CLAUDE_DIR/.i-have-adhd-always" ;;
    compact) rm -f "$CLAUDE_DIR/.i-have-adhd-always" ;;
  esac

  # token audit + lessons helper; stack lessons inbox; where the kit repo lives (for stack-sync)
  local py; py="$(pick_python)" || py=""
  [ -n "$py" ] || die "no Python 3.8+ for agent-token-audit (uv python install 3.13)"
  sed "1s|.*|#!$py|" "$HERE/token-audit.py" > "$BIN_DIR/agent-token-audit"
  chmod 755 "$BIN_DIR/agent-token-audit"
  install -m 644 "$HERE/token_audit_find.py" "$BIN_DIR/token_audit_find.py"   # imported by agent-token-audit
  sed "1s|.*|#!$py|" "$HERE/token-usage.py" > "$BIN_DIR/agent-token-usage"
  chmod 755 "$BIN_DIR/agent-token-usage"
  sed "1s|.*|#!$py|" "$HERE/hiccups.py" > "$BIN_DIR/agent-hiccups"
  chmod 755 "$BIN_DIR/agent-hiccups"
  install -m 644 "$HERE/"hiccup_{rules,more,list}.py "$BIN_DIR/"   # imported by agent-hiccups
  sed "1s|.*|#!$py|" "$HERE/clean.py" > "$BIN_DIR/agent-clean"
  install -m 644 "$HERE/"clean_{git,todo}.py "$BIN_DIR/"   # imported by agent-clean
  chmod 755 "$BIN_DIR/agent-clean"
  install -m 755 "$HERE/cpu-gate.sh" "$BIN_DIR/agent-cpu-gate"
  install -m 644 "$HERE/"{context_gate,secret_guard_{args,settings,shell},wait_guard_procs}.py "$BIN_DIR/"   # the next three need them
  sed "1s|.*|#!$py|" "$HERE/context-nudge.py" > "$BIN_DIR/agent-context-nudge"
  chmod 755 "$BIN_DIR/agent-context-nudge"
  sed "1s|.*|#!$py|" "$HERE/secret-guard.py" > "$BIN_DIR/agent-secret-guard"
  chmod 755 "$BIN_DIR/agent-secret-guard"
  sed "1s|.*|#!$py|" "$HERE/wait-guard.py" > "$BIN_DIR/agent-wait-guard"
  chmod 755 "$BIN_DIR/agent-wait-guard"
  sed "1s|.*|#!$py|" "$HERE/call-cap.py" > "$BIN_DIR/agent-call-cap"
  chmod 755 "$BIN_DIR/agent-call-cap"
  install -m 755 "$HERE/lessons.sh" "$BIN_DIR/agent-lessons"
  install -m 755 "$HERE/update.sh" "$BIN_DIR/agent-stack-update"
  ln -sfn "$HERE/report.sh" "$BIN_DIR/agent-stack-report"   # link: it reads install.sh from the kit
  [ -f "$CLAUDE_DIR/agent-stack/lessons-inbox.md" ] || \
    printf '# Stack lessons inbox\n\nStack lessons from this server. Format: /lesson skill. Send with: agent-lessons stack-sync\n\n<!-- entries below -->\n' \
    > "$CLAUDE_DIR/agent-stack/lessons-inbox.md"
  if git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1; then printf '%s\n' "$HERE" > "$CLAUDE_DIR/agent-stack/kit-path"
  else warn "kit folder is not a git clone: 'agent-lessons stack-sync' will need --repo <clone>"; fi

  # project template + per-project initializer
  rm -rf "$CLAUDE_DIR/templates/product-brand-project"
  mkdir -p "$CLAUDE_DIR/templates"
  cp -a "$HERE/project-template" "$CLAUDE_DIR/templates/product-brand-project"
  # agent-project-init is split into parts: copy them together (a stable copy, not the kit clone,
  # which agent-lessons stack-sync switches between branches), then link the entry script
  local pi="$HOME/.local/share/agent-stack/project-init"
  rm -rf "${pi:?}"; mkdir -p "$pi/lib"
  install -m 755 "$HERE/project-init.sh" "$pi/project-init.sh"
  install -m 644 "$HERE"/lib/init-*.sh "$pi/lib/"
  ln -sfn "$pi/project-init.sh" "$BIN_DIR/agent-project-init"
  log "template -> $CLAUDE_DIR/templates/product-brand-project, initializer -> $BIN_DIR/agent-project-init"
}
