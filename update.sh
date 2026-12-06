#!/usr/bin/env bash
# agent-stack-update: opt-in automatic server update (installed by bootstrap as ~/.local/bin/agent-stack-update).
#
#   agent-stack-update --enable [--no-push-key]   turn on the daily update (systemd user timer, else cron)
#   agent-stack-update --disable                  turn it off
#   agent-stack-update --status                   scheduler, last result, log path
#   agent-stack-update --run [--force]            one update now (what the timer runs)
#
# A run: lock, skip while a Claude session runs, fetch the kit, stop when there is nothing new,
# else run install.sh without a terminal. --force runs even when nothing is new or a session runs.
# Never uses sudo: base packages, Node and gh upgrades stay manual (install.sh --install-prereqs). Log and last result in
# ~/.local/state/agent-stack/. See UPGRADE.md.
set -uo pipefail

KIT="${AGENT_STACK_DIR:-$HOME/agent-stack}"
REF="${AGENT_STACK_REF:-main}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/agent-stack"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
SELF="$HOME/.local/bin/agent-stack-update"
TAG="# agent-stack-update"
export PATH="$HOME/.local/bin:$PATH"   # timers and cron start with a short PATH; claude, gh, node, uv live here

log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }
die() { echo "agent-stack-update: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

scheduler() { # systemd (user bus reachable), cron, or none; AGENT_STACK_UPDATE_SCHEDULER overrides (tests)
  if [ -n "${AGENT_STACK_UPDATE_SCHEDULER:-}" ]; then echo "$AGENT_STACK_UPDATE_SCHEDULER"; return; fi
  if have systemctl && systemctl --user show-environment >/dev/null 2>&1; then echo systemd
  elif have crontab; then echo cron
  else echo none; fi
}

enabled() { # prints the scheduler in use, fails when off
  if [ -f "$UNIT_DIR/agent-stack-update.timer" ]; then echo systemd; return 0; fi
  if have crontab && crontab -l 2>/dev/null | grep -F "$TAG" >/dev/null; then echo cron; return 0; fi
  return 1
}

write_units() {
  mkdir -p "$UNIT_DIR"
  cat > "$UNIT_DIR/agent-stack-update.service" <<EOF
[Unit]
Description=agent-stack kit update (agent-stack-update --run)
After=network-online.target

[Service]
Type=oneshot
ExecStart=$SELF --run
Nice=10
EOF
  cat > "$UNIT_DIR/agent-stack-update.timer" <<'EOF'
[Unit]
Description=Daily agent-stack kit update

[Timer]
OnCalendar=*-*-* 03:00:00
RandomizedDelaySec=2h
Persistent=true

[Install]
WantedBy=timers.target
EOF
}

cron_line() { # minute spread by host name so servers do not all update at once
  local m; m=$(( $(uname -n | cksum | cut -d' ' -f1) % 60 ))
  echo "$m 3 * * * $SELF --run >/dev/null 2>&1 $TAG"
}

do_enable() {
  mkdir -p "$CONF" "$STATE"
  : > "$CONF/update-args"
  for a in "$@"; do
    case "$a" in --no-push-key) echo "$a" >> "$CONF/update-args" ;; *) die "unknown option for --enable: $a" ;; esac
  done
  case "$(scheduler)" in
    systemd)
      write_units
      systemctl --user daemon-reload && systemctl --user enable --now agent-stack-update.timer >/dev/null 2>&1 \
        || die "systemctl --user enable failed"
      if [ "$(loginctl show-user "${USER:-$(id -un)}" -p Linger --value 2>/dev/null)" != "yes" ]; then
        loginctl enable-linger "${USER:-$(id -un)}" 2>/dev/null \
          || echo "note: timer runs only while you are logged in. Ask root once: loginctl enable-linger ${USER:-$(id -un)}"
      fi
      echo "auto-update on: systemd user timer, daily 03:00 to 05:00 (server time)" ;;
    cron)
      { crontab -l 2>/dev/null | grep -vF "$TAG"; cron_line; } | crontab - || die "crontab write failed"
      echo "auto-update on: cron, daily at 03:$(cron_line | cut -d' ' -f1 | sed 's/^\(.\)$/0\1/')" ;;
    *) die "no systemd user session and no crontab: run ~/agent-stack/install.sh by hand (UPGRADE.md)" ;;
  esac
}

do_disable() {
  if [ -f "$UNIT_DIR/agent-stack-update.timer" ]; then
    have systemctl && systemctl --user disable --now agent-stack-update.timer >/dev/null 2>&1
    rm -f "$UNIT_DIR/agent-stack-update.timer" "$UNIT_DIR/agent-stack-update.service"
    have systemctl && systemctl --user daemon-reload >/dev/null 2>&1
  fi
  if have crontab && crontab -l 2>/dev/null | grep -F "$TAG" >/dev/null; then
    crontab -l 2>/dev/null | grep -vF "$TAG" | crontab -
  fi
  echo "auto-update off"
}

do_refresh() { # bootstrap: rewrite the units of an enabled timer (new kit version), change nothing else
  [ "$(enabled)" = systemd ] || return 0
  write_units
  have systemctl && systemctl --user daemon-reload >/dev/null 2>&1
  return 0
}

do_status() {
  local s; s="$(enabled)" || s="off"
  echo "auto-update: $s"
  [ "$s" = systemd ] && have systemctl && systemctl --user list-timers agent-stack-update.timer --no-pager 2>/dev/null | sed -n 2p
  if [ -f "$STATE/last-update" ]; then echo "last run: $(cat "$STATE/last-update")"; else echo "last run: never"; fi
  echo "log: $STATE/update.log"
}

claude_busy() { # a Claude Code session of this user is running: bootstrap would change its plugins and settings
  have pgrep && pgrep -u "$(id -u)" -f "${AGENT_STACK_UPDATE_BUSY:-(^|/)claude( |$)}" >/dev/null 2>&1
}

result() { # result <ok|fail|skip> <text>
  log "$1: $2"
  [ "$1" = skip ] || printf '%s %s %s\n' "$(date -u +%FT%TZ)" "$1" "$2" > "$STATE/last-update"
}

do_run() {
  local force=0 rc args=()
  [ "${1:-}" = "--force" ] && force=1
  mkdir -p "$STATE"
  exec 9>"$STATE/update.lock"
  if have flock; then flock -n 9 || { log "skip: another update is running"; return 0; }; fi
  if [ "$force" = 0 ] && claude_busy; then result skip "a Claude session is running; next run tries again"; return 0; fi
  [ -d "$KIT/.git" ] || { result fail "$KIT is not a git clone"; return 1; }
  if ! git -C "$KIT" fetch -q origin "$REF" 2>>"$STATE/update.log"; then result fail "cannot fetch the kit (offline?)"; return 1; fi
  if [ "$force" = 0 ] && [ "$(git -C "$KIT" rev-parse HEAD)" = "$(git -C "$KIT" rev-parse "origin/$REF")" ] \
     && grep -q ' ok ' "$STATE/last-update" 2>/dev/null; then
    result ok "kit already at $(git -C "$KIT" rev-parse --short HEAD), nothing new"; return 0
  fi
  if git -C "$KIT" rev-parse -q --verify "refs/heads/$REF" >/dev/null \
     && ! git -C "$KIT" merge-base --is-ancestor "refs/heads/$REF" "origin/$REF"; then
    result fail "local $REF in $KIT has commits that are not on origin: not running them unattended"; return 1
  fi
  [ -f "$CONF/update-args" ] && mapfile -t args < "$CONF/update-args"
  log "update from $(git -C "$KIT" rev-parse --short HEAD) to $(git -C "$KIT" rev-parse --short "origin/$REF")"
  AGENT_STACK_RUN=auto-update sh "$KIT/install.sh" "${args[@]}" </dev/null >>"$STATE/update.log" 2>&1; rc=$?   # failure report says so
  if [ "$rc" = 0 ]; then result ok "kit at $(git -C "$KIT" rev-parse --short HEAD)"
  else result fail "install.sh exit $rc, see $STATE/update.log"; fi
  # keep the log short
  if [ -f "$STATE/update.log" ] && [ "$(wc -l < "$STATE/update.log")" -gt 2000 ]; then
    tail -n 1000 "$STATE/update.log" > "$STATE/update.log.tmp" && mv "$STATE/update.log.tmp" "$STATE/update.log"
  fi
  return "$rc"
}

main() {
  case "${1:-}" in
    --enable) shift; do_enable "$@" ;;
    --disable) do_disable ;;
    --refresh) do_refresh ;;
    --status|"") do_status ;;
    --run) shift; mkdir -p "$STATE"; do_run "$@" >>"$STATE/update.log" 2>&1 ;;
    *) die "unknown option: $1 (see the header of this script)" ;;
  esac
}
# The update replaces this file while it runs: bash has read all of main before it starts, and exits after it.
{ main "$@"; exit $?; }
