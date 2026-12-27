#!/usr/bin/env bash
# agent-stack bootstrap part: private repos and other forges (decision 33). Server questions with saved
# answers, the pinned forge CLI (only when private repos are on), agent-repo-access and agent-forge; GitHub access (gh login, kit deploy key). Also the two opt-in schedules (auto-update, weekly token report).
# Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

ACCESS_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack"

server_choice() { # server_choice <file> <flag on|off|""> <question>: sets CHOICE from the flag, else the saved
  # answer, else a question (terminal only). No terminal and no answer yet: off for this run, asked next time.
  local f="$ACCESS_CONF/$1" v="$2" a=""
  if [ -z "$v" ]; then v="$(cat "$f" 2>/dev/null || true)"; fi
  if [ -z "$v" ] && [ -t 0 ] && [ -t 2 ]; then
    read -r -p "$3 [y/N] " a || true
    case "$a" in y|Y|yes) v=on ;; *) v=off ;; esac
  fi
  if [ -n "$v" ] && [ "$(cat "$f" 2>/dev/null || true)" != "$v" ]; then
    mkdir -p "$ACCESS_CONF"; echo "$v" > "$f"; log "$1: $v (kept until changed)"
  fi
  CHOICE="${v:-off}"
}

install_forge() {
  if tool_is forge "$FORGE_V" version; then log "forge $FORGE_V present"; return 0; fi
  local a=amd64 sha="FORGE_SHA_$ARCH"; [ "$ARCH" = aarch64 ] && a=arm64
  unpack_verified "https://github.com/git-pkgs/forge/releases/download/v$FORGE_V/forge_${FORGE_V}_linux_$a.tar.gz" "${!sha}" "$BIN_DIR" forge
  chmod +x "$BIN_DIR/forge"; log "forge $FORGE_V installed (PRs and merges on GitLab, Forgejo, Gitea, Bitbucket)"
}

setup_access() { # setup_access <private on|off|""> <gh-git on|off|"">
  local priv ghgit ad="$HOME/.local/share/agent-stack/repo-access"
  # commands: always installed (small); agent-forge says "not set up" until the owner runs agent-repo-access
  rm -rf "${ad:?}"; mkdir -p "$ad/lib"
  install -m 755 "$HERE/repo-access.sh" "$ad/repo-access.sh"
  install -m 644 "$HERE"/lib/access-*.sh "$ad/lib/"
  ln -sfn "$ad/repo-access.sh" "$BIN_DIR/agent-repo-access"
  install -m 755 "$HERE/forge.sh" "$BIN_DIR/agent-forge"
  install -m 755 "$HERE/headless-check.sh" "$BIN_DIR/agent-headless-check"
  install -m 755 "$HERE/mcp-share.sh" "$BIN_DIR/agent-mcp-share"
  # shared MCP servers (decision 55): only where the owner added one; keeps the bridge at its pin
  "$BIN_DIR/agent-mcp-share" upgrade || warn "agent-mcp-share upgrade failed: agent-mcp-share status"

  server_choice private-repos "$1" "Do projects on this server use private repos, another forge than github.com, or private dependencies?"; priv="$CHOICE"
  if [ "$priv" = on ]; then install_forge; log "private repos: in each such repo run 'agent-repo-access setup' (owner, terminal)"; fi

  if have gh && gh auth status >/dev/null 2>&1; then
    server_choice gh-git "$2" "Let git use the gh login for HTTPS on github.com (gh auth setup-git)?"; ghgit="$CHOICE"
    if [ "$ghgit" = on ]; then gh auth setup-git >/dev/null 2>&1 && log "git uses the gh login on github.com" || warn "gh auth setup-git failed"; fi
  fi
}

verify_access() {
  chk "agent-repo-access"      test -x "$BIN_DIR/agent-repo-access"
  chk "agent-forge"            test -x "$BIN_DIR/agent-forge"
  [ "$(cat "$ACCESS_CONF/private-repos" 2>/dev/null || true)" = on ] || return 0
  chk "forge $FORGE_V"         tool_is forge "$FORGE_V" version
  local out rc=0 l
  out="$("$BIN_DIR/agent-repo-access" check --all 2>&1)" || rc=$?
  while IFS= read -r l; do case "$l" in WARN*) warn "repo access: ${l#WARN }" ;; esac; done <<<"$out"
  [ "$rc" != 0 ] || ok "repo access: every set-up repo fetches and pushes"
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
  if git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1; then
    "$BIN_DIR/agent-lessons" identity --repo "$HERE" || warn "kit clone: public git identity not set"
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

# Moved here from bootstrap-config.sh for the file size limit (decision 56 needed the room).
# ---------- auto-update: opt-in, the owner's choice is kept on later runs ----------
setup_auto_update() { # setup_auto_update <on|off|"">
  case "$1" in
    on)  if [ "$PUSH_KEY" = "1" ]; then "$BIN_DIR/agent-stack-update" --enable
         else "$BIN_DIR/agent-stack-update" --enable --no-push-key; fi || warn "auto-update not turned on: see message above" ;;
    off) "$BIN_DIR/agent-stack-update" --disable ;;
    *)   "$BIN_DIR/agent-stack-update" --refresh ;;
  esac
}

# ---------- weekly token report: opt-in, the owner's choice is kept on later runs ----------
setup_token_report() { # setup_token_report <on|off|"">
  case "$1" in
    on)  "$BIN_DIR/agent-token-usage" --enable || warn "token report not turned on: see message above" ;;
    off) "$BIN_DIR/agent-token-usage" --disable ;;
    *)   "$BIN_DIR/agent-token-usage" --refresh ;;
  esac
}
