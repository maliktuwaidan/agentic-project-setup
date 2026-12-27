#!/usr/bin/env bash
# agent-stack bootstrap part: permission mode of new sessions (decision 67). Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2154  # shared variables live in bootstrap.sh and the other parts

# Default: bypassPermissions, with Claude Code's one-time warning accepted (owner choice). --no-bypass (saved): auto.
bypass_on() { # bypass_on [on|off]: saves a flag, else the saved choice; default on
  local f="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/bypass"
  if [ -n "${1:-}" ]; then
    mkdir -p "${f%/*}"; echo "$1" > "$f"; log "bypass mode: $1 (kept until changed)"
  fi
  [ "$(cat "$f" 2>/dev/null || echo on)" = on ]
}

bypass_blocked() { # prints why bypass cannot work here; empty: it can
  local f
  # with bypass in its settings Claude Code does not start at all as root (seen on 2.1.358)
  if [ "$(id -u)" = 0 ]; then echo "Claude Code does not start in bypass mode as root"; return 0; fi
  for f in "$CLAUDE_DIR/settings.json" "${MANAGED_SETTINGS:-/etc/claude-code/managed-settings.json}"; do
    if jq -e '.permissions.disableBypassPermissionsMode == "disable"' "$f" >/dev/null 2>&1; then echo "$f turns bypass mode off"; return 0; fi
  done
}

install_permission_mode() { # install_permission_mode [on|off]
  local s="$CLAUDE_DIR/settings.json" moved="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/bypass-moved" want=auto force=0 why cur
  if bypass_on "${1:-}"; then want=bypassPermissions; fi
  [ "${1:-}" != on ] || force=1
  why="$(bypass_blocked)"
  if [ "$want" = bypassPermissions ] && [ -n "$why" ]; then warn "$why: permission mode auto instead"; want=auto; fi
  [ -f "$s" ] || echo '{}' > "$s"
  cur="$(jq -r '.permissions.defaultMode // ""' "$s")"
  # none set: the kit's choice. auto was the kit's old default: it moves to bypass once; an auto set later is yours,
  # and so is every other mode. --bypass always sets it; --no-bypass, root or a managed "off" always end it.
  if [ "$want" = auto ]; then
    case "$cur" in ""|bypassPermissions) cur=auto ;; esac
  elif [ -z "$cur" ] || [ "$force" = 1 ] || { [ "$cur" = auto ] && [ ! -e "$moved" ]; }; then cur=bypassPermissions; fi
  cp -p "$s" "$s.tmp"   # keeps the file mode
  # the warning key goes with the mode; a false you set stays, and the warning then shows
  jq --arg m "$cur" '.permissions.defaultMode as $old | .permissions.defaultMode = $m
    | if $m == "bypassPermissions" then (if has("skipDangerousModePermissionPrompt") then . else .skipDangerousModePermissionPrompt = true end)
      elif $old == "bypassPermissions" then del(.skipDangerousModePermissionPrompt) else . end' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
  if [ "$want" = bypassPermissions ]; then mkdir -p "${moved%/*}"; : > "$moved"; fi
  if [ "$cur" = bypassPermissions ]; then
    warn "new sessions start in bypass mode: no permission prompts and no safety check of a call; its one-time warning is accepted for you. Off: ~/agent-stack/install.sh --no-bypass"
  else log "permission mode of new sessions: $cur"; fi
}

verify_permission_mode() { # uses ok, bad and warn of verify()
  local s="$CLAUDE_DIR/settings.json" cur why
  cur="$(jq -r '.permissions.defaultMode // "none"' "$s" 2>/dev/null)"; why="$(bypass_blocked)"
  case "$cur" in
    bypassPermissions)
      if [ -n "$why" ]; then bad "permission mode bypassPermissions, but $why: run $HERE/install.sh"
      elif jq -e '.skipDangerousModePermissionPrompt == true' "$s" >/dev/null; then ok "permission mode bypassPermissions, warning accepted"
      else warn "permission mode bypassPermissions, but its warning is not accepted: background sessions still prompt; start claude once in a terminal and accept it"; fi ;;
    auto)
      if [ -n "$why" ]; then ok "permission mode auto ($why)"
      elif bypass_on; then warn "permission mode auto (yours): the kit default is bypass; ~/agent-stack/install.sh --bypass sets it, --no-bypass ends this line"
      else ok "permission mode auto (--no-bypass)"; fi ;;
    *) warn "permission mode '$cur' (yours): routine prompts stay; ~/agent-stack/install.sh --bypass stops them" ;;
  esac
}
