#!/usr/bin/env bash
# agent-stack bootstrap part: permission guards, sandbox, token env, settings merge, config, GitHub access. Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

# ---------- permission guards (replace the ECC guard hooks) ----------
PERM_DENY='[
  "Bash(*--no-verify*)",
  "Bash(*LEFTHOOK=0*)",
  "Bash(git push *--force*)",
  "Bash(git push -f *)",
  "Bash(git push * -f)",
  "Bash(git push * -f *)",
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
  "Read(~/.claude/.credentials.json)",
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
  "Edit(~/.local/share/agent-stack/**)",
  "Bash(fnox)",
  "Bash(fnox *)",
  "Bash(*agent-secrets init*)",
  "Bash(*agent-secrets set *)",
  "Bash(*agent-secrets rm *)",
  "Bash(*agent-secrets remove *)",
  "Bash(*agent-secrets allow *)",
  "Bash(*agent-secrets revoke *)",
  "Bash(*git config *)",
  "Bash(*git -c *)",
  "Bash(*gh auth token*)",
  "Bash(*--show-token*)",
  "mcp__plugin_graphify_graphify"
]'
# mcp__plugin_graphify_graphify: the plugin starts graphify MCP, but agents use the graphify CLI (core rule 2):
# MCP ignores .graphifyrc (budget 2000, depth 3) and has no def/callers/chain. Measured 2026-12-06.
# git and gh run with no prompt. Local git runs in the sandbox (auto-allow); network git and gh
# run outside it (excludedCommands) and need these allow rules. agent-guard checks them first.
PERM_ALLOW='[
  "Bash(git *)",
  "Bash(gh *)",
  "Bash(agent-secrets run *)",
  "Bash(agent-secrets list*)",
  "Bash(agent-secrets ls*)",
  "Bash(agent-secrets doctor*)",
  "Bash(agent-secrets ci-check*)",
  "Bash(agent-lessons status*)",
  "Bash(agent-lessons stack-sync*)",
  "Bash(agent-lessons check-push*)"
]'
PERM_ASK='[
  "Bash(rm -rf /*)",
  "Bash(rm -rf ~*)",
  "Bash(gh release *)",
  "Bash(gh repo delete *)"
]'
# v4 asks that git auto-allow replaced: removed from settings.json on update
PERM_ASK_RETIRED='[
  "Bash(git reset --hard*)",
  "Bash(git clean -f*)",
  "Bash(git push * main)",
  "Bash(git push * master)"
]'

# ---------- Bash sandbox (user settings: a repo cannot widen these) ----------
# Auto-allow: sandboxed commands run with no prompt. Strict: no unsandboxed retry.
# Outside the sandbox only: git network commands (SSH deploy key, gh credential helper), gh (its
# token file is denied inside), agent-secrets (needs the secrets key), agent-lessons (kit clone).
# Credentials: env vars unset before each sandboxed command; files via the Read deny rules above.
SANDBOX_ADD='{
  "enabled": true,
  "failIfUnavailable": true,
  "autoAllowBashIfSandboxed": true,
  "allowUnsandboxedCommands": false,
  "excludedCommands": [
    "git push *", "git fetch *", "git pull *", "git clone *", "git ls-remote *",
    "rtk git push *", "rtk git fetch *", "rtk git pull *", "rtk git clone *", "rtk git ls-remote *",
    "gh *", "rtk gh *",
    "agent-secrets *", "agent-lessons *"
  ],
  "filesystem": {
    "allowWrite": ["~/.npm", "~/.cache", "~/.local/share/rtk"]
  },
  "network": {
    "allowedDomains": [
      "github.com", "*.github.com", "*.githubusercontent.com",
      "registry.npmjs.org", "pypi.org", "files.pythonhosted.org",
      "crates.io", "*.crates.io", "proxy.golang.org", "sum.golang.org"
    ]
  },
  "credentials": {
    "envVars": [
      {"name": "GH_TOKEN", "mode": "deny"},
      {"name": "GITHUB_TOKEN", "mode": "deny"},
      {"name": "FORGEJO_TOKEN", "mode": "deny"},
      {"name": "ANTHROPIC_API_KEY", "mode": "deny"},
      {"name": "FNOX_AGE_KEY", "mode": "deny"},
      {"name": "OP_SERVICE_ACCOUNT_TOKEN", "mode": "deny"}
    ]
  }
}'
GUARD_HOOK_CMD="$BIN_DIR/agent-guard"

# ---------- token settings ----------
# PONYTAIL_MAP=0: graphify is the code map, ponytail's own map would add ~600 tok per session.
# PONYTAIL_SUBAGENT_MATCHER: no ponytail rules (~830 tok) for read-only subagents.
# GRAPHIFY_HOOK_NUDGE_CAP=1: the rules already say "graphify first"; one reminder per agent is enough.
ENV_ADD='{
  "PONYTAIL_QUIET_STARTUP": "1",
  "PONYTAIL_MAP": "0",
  "PONYTAIL_SUBAGENT_MATCHER": "^(?!(explore|plan|statusline-setup|claude-code-guide)$)",
  "GRAPHIFY_HOOK_NUDGE_CAP": "1",
  "RTK_TELEMETRY_DISABLED": "1"
}'
MAIN_HOOK_CMD='cat "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/agent-stack/MAIN.md"'

# ---------- settings merge (keeps the user's own entries) ----------
merge_settings() { # merge_settings <settings.json>
  local s="$1"
  [ -f "$s" ] || echo '{}' > "$s"
  backup "$s"
  jq --argjson deny "$PERM_DENY" --argjson ask "$PERM_ASK" --argjson allow "$PERM_ALLOW" \
     --argjson retired "$PERM_ASK_RETIRED" --argjson sb "$SANDBOX_ADD" \
     --arg main "$MAIN_HOOK_CMD" --arg guard "$GUARD_HOOK_CMD" --argjson ENV_ADD "$ENV_ADD" '
    def ounion($a; $b): reduce $b[] as $x ($a; if index([$x]) then . else . + [$x] end);
    def nounion($a; $b): reduce $b[] as $x ($a; if any(.[]; .name == $x.name) then . else . + [$x] end);
    def nohook($h; $needle): ($h // []) | map(select((.hooks // []) | map(.command // "") | any(contains($needle)) | not));
    # retired asks go once, together with the git allow rule that replaced them (checked before the merge);
    # an ask you add back later stays
    (if ((.permissions.allow // []) | index(["Bash(git *)"])) != null then [] else $retired end) as $retired
    | .env = ($ENV_ADD + (.env // {}))
    | .hooks = (.hooks // {})
    | .hooks.SessionStart = (nohook(.hooks.SessionStart; "agent-stack/MAIN.md")
        + [{"matcher":"startup|clear|compact","hooks":[{"type":"command","command":$main}]}])
    | .hooks.PreToolUse = ([{"matcher":"Bash","hooks":[{"type":"command","command":$guard}]}]
        + nohook(.hooks.PreToolUse; "agent-guard"))
    | .permissions = (.permissions // {})
    | .permissions.deny  = ounion(.permissions.deny  // []; $deny)
    | .permissions.allow = ounion(.permissions.allow // []; $allow)
    | .permissions.ask   = ounion((.permissions.ask // []) - $retired; $ask)
    # auto mode: no prompts for routine work; ask rules, deny rules, the sandbox and the classifier still stop risky ones.
    # Only when you set none (yours wins). Claude Code ignores "auto" in project settings, so a repo cannot set it.
    | .permissions.defaultMode = (.permissions.defaultMode // "auto")
    | .sandbox = (.sandbox // {})
    | .sandbox.enabled = $sb.enabled
    | .sandbox.failIfUnavailable = $sb.failIfUnavailable
    | .sandbox.autoAllowBashIfSandboxed = $sb.autoAllowBashIfSandboxed
    | .sandbox.allowUnsandboxedCommands = $sb.allowUnsandboxedCommands
    | .sandbox.excludedCommands = ounion(.sandbox.excludedCommands // []; $sb.excludedCommands)
    | .sandbox.filesystem.allowWrite = ounion(.sandbox.filesystem.allowWrite // []; $sb.filesystem.allowWrite)
    | .sandbox.network.allowedDomains = ounion(.sandbox.network.allowedDomains // []; $sb.network.allowedDomains)
    | .sandbox.credentials.envVars = nounion(.sandbox.credentials.envVars // []; $sb.credentials.envVars)
  ' "$s" > "$s.tmp"
  mv "$s.tmp" "$s"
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
  if [ -f "$f" ] && cmp -s "$tmp" "$f"; then rm -f "$tmp"; return 0; fi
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
  log "wrote $CLAUDE_DIR/CLAUDE.md (core, all agents) and agent-stack/MAIN.md (main session only)"

  # RTK hook + RTK.md (CLAUDE.md already carries @RTK.md)
  RTK_TELEMETRY_DISABLED=1 rtk init -g --auto-patch </dev/null

  # secrets store, guard hook, wrapper (before settings: the sandbox denies need the folders to exist)
  install -m 755 "$HERE/secrets.sh" "$BIN_DIR/agent-secrets"
  install -m 755 "$HERE/guard.sh" "$BIN_DIR/agent-guard"
  "$BIN_DIR/agent-secrets" init
  mkdir -p "$HOME/.ssh" "$HOME/.config/gh" && chmod 700 "$HOME/.ssh"

  # settings.json: env, hooks, permission guards, sandbox. Ordered union keeps "!" carve-outs after their rules.
  merge_settings "$CLAUDE_DIR/settings.json"
  log "merged env, hooks, permission guards and sandbox into $CLAUDE_DIR/settings.json"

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

# ---------- auto-update: opt-in, the owner's choice is kept on later runs ----------
setup_auto_update() { # setup_auto_update <on|off|"">
  case "$1" in
    on)  if [ "$PUSH_KEY" = "1" ]; then "$BIN_DIR/agent-stack-update" --enable
         else "$BIN_DIR/agent-stack-update" --enable --no-push-key; fi || warn "auto-update not turned on: see message above" ;;
    off) "$BIN_DIR/agent-stack-update" --disable ;;
    *)   "$BIN_DIR/agent-stack-update" --refresh ;;
  esac
}

# ---------- GitHub access: gh login + kit deploy key ----------
setup_github() {
  if have gh && ! gh auth status >/dev/null 2>&1; then
    if [ -t 0 ] && [ -t 1 ]; then
      log "gh login (device code: open the URL it prints on any machine)"
      gh auth login --hostname github.com --git-protocol https --web || warn "gh login skipped"
    else
      warn "gh not logged in and no terminal: set GH_TOKEN or run 'gh auth login' later"
    fi
  fi
  [ "$PUSH_KEY" = "1" ] || { log "kit deploy key skipped (--no-push-key)"; return 0; }
  git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1 || { warn "kit is not a git clone: no deploy key"; return 0; }
  log "kit deploy key"
  local rc=0
  "$BIN_DIR/agent-lessons" push-key --repo "$HERE" || rc=$?
  case "$rc" in
    0) ;;
    3) warn "add the deploy key shown above, then run: agent-lessons check-push" ;;
    *) warn "deploy key step failed (rc=$rc): see output above" ;;
  esac
}
