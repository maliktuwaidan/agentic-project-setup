#!/usr/bin/env bash
# agent-stack-update: opt-in automatic server update (installed by bootstrap as ~/.local/bin/agent-stack-update).
#
#   agent-stack-update --enable [--no-push-key]   turn on the automatic update (systemd user timer, else cron)
#   agent-stack-update --disable                  turn it off
#   agent-stack-update --status                   scheduler, last result, why the last run was skipped, log path
#   agent-stack-update --run [--force]            one update now (what the timer runs)
#
# The timer calls --run every hour. A run: lock, stop when one already ran today (server time), skip while a Claude
# session was active in the last 30 minutes, fetch the kit, stop when there is nothing new, else run install.sh without a
# terminal. So: at most one update a day, and a skipped one is tried again an hour later. --force ignores all three checks.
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
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
IDLE_MIN=30
WHEN="tries every hour, at most one update a day, only after $IDLE_MIN minutes with no Claude activity"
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
  if have crontab && crontab -l 2>/dev/null | LC_ALL=C grep -v '^[[:space:]]*#' | LC_ALL=C grep -F "$TAG" >/dev/null; then echo cron; return 0; fi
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
Description=Hourly try of the daily agent-stack kit update

[Timer]
OnCalendar=hourly
RandomizedDelaySec=10min
Persistent=true

[Install]
WantedBy=timers.target
EOF
}

cron_line() { # minute spread by host name so servers do not all update at once
  local m; m=$(( $(uname -n | cksum | cut -d' ' -f1) % 60 ))
  echo "$m * * * * $SELF --run >/dev/null 2>&1 $TAG"
}

write_cron() { # write_cron <current crontab>; LC_ALL=C: in a UTF-8 locale grep drops lines with other bytes
  { [ -z "$1" ] || printf '%s\n' "$1" | LC_ALL=C grep -vF "$TAG"; cron_line; } | crontab -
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
      echo "auto-update on: systemd user timer, $WHEN" ;;
    cron)
      write_cron "$(crontab -l 2>/dev/null)" || die "crontab write failed"
      echo "auto-update on: cron, $WHEN" ;;
    *) die "no systemd user session and no crontab: run ~/agent-stack/install.sh by hand (UPGRADE.md)" ;;
  esac
}

do_disable() {
  if [ -f "$UNIT_DIR/agent-stack-update.timer" ]; then
    have systemctl && systemctl --user disable --now agent-stack-update.timer >/dev/null 2>&1
    rm -f "$UNIT_DIR/agent-stack-update.timer" "$UNIT_DIR/agent-stack-update.service"
    have systemctl && systemctl --user daemon-reload >/dev/null 2>&1
  fi
  if have crontab && crontab -l 2>/dev/null | LC_ALL=C grep -F "$TAG" >/dev/null; then
    crontab -l 2>/dev/null | LC_ALL=C grep -vF "$TAG" | crontab -
  fi
  echo "auto-update off"
}

do_refresh() { # bootstrap: rewrite the units or cron line when on (new kit version), change nothing else
  local cur
  case "$(enabled)" in
    systemd) write_units; have systemctl && systemctl --user daemon-reload >/dev/null 2>&1 ;;
    cron) cur="$(crontab -l 2>/dev/null)" || return 0   # not readable now: writing would lose the other lines
      LC_ALL=C grep -xF "$(cron_line)" <<<"$cur" >/dev/null || write_cron "$cur" ;;
  esac
  return 0
}

do_status() {
  local s; s="$(enabled)" || s="off"
  echo "auto-update: $s"
  [ "$s" = systemd ] && have systemctl && systemctl --user list-timers agent-stack-update.timer --no-pager 2>/dev/null | sed -n 2p
  if [ -f "$STATE/last-update" ]; then echo "last run: $(cat "$STATE/last-update")"; else echo "last run: never"; fi
  [ -f "$STATE/last-skip" ] && echo "last skip: $(cat "$STATE/last-skip")"
  echo "log: $STATE/update.log"
}

claude_idle() { # no transcript (session or subagent) changed lately; else WHY. An open process says nothing: some stay idle for days
  local new
  WHY="cannot read the Claude activity in $CLAUDE_DIR/projects"
  new="$(find -L "$CLAUDE_DIR/projects" -type f -mmin "-$IDLE_MIN" 2>/dev/null)" || return 1
  WHY="a Claude session was active in the last $IDLE_MIN minutes"
  [ -z "$new" ]
}

ran_today() { # an update started today, good or bad: a failing install must not repeat (and report) every hour
  [ -f "$STATE/last-update" ] && [ "$(date -r "$STATE/last-update" +%F)" = "$(date +%F)" ]
}

result() { # result <ok|fail|skip> <text>
  log "$1: $2"
  if [ "$1" = skip ]; then printf '%s %s\n' "$(date -u +%FT%TZ)" "$2" > "$STATE/last-skip"; return; fi
  record "$1" "$2"
}

record() { # record <ok|fail> <text>
  printf '%s %s %s\n' "$(date -u +%FT%TZ)" "$1" "$2" > "$STATE/last-update"
  rm -f "$STATE/last-skip"
}

do_run() {
  local force=0 rc args=()
  [ "${1:-}" = "--force" ] && force=1
  mkdir -p "$STATE"
  exec 9>"$STATE/update.lock"
  if have flock; then flock -n 9 || { result skip "another update is running"; return 0; }; fi
  if [ "$force" = 0 ]; then
    ! ran_today || return 0
    claude_idle || { result skip "$WHY; tries again in an hour"; return 0; }
  fi
  [ -d "$KIT/.git" ] || { result fail "$KIT is not a git clone"; return 1; }
  if ! git -C "$KIT" fetch -q origin "$REF" 2>>"$STATE/update.log"; then result skip "cannot fetch the kit (offline?); tries again in an hour"; return 1; fi
  if git -C "$KIT" rev-parse -q --verify "refs/heads/$REF" >/dev/null \
     && ! git -C "$KIT" merge-base --is-ancestor "refs/heads/$REF" "origin/$REF"; then
    result fail "local $REF in $KIT has commits that are not on origin: not running them unattended"; return 1
  fi
  # the installed commit (written by bootstrap), not the clone HEAD: the clone can move without an install
  if [ "$force" = 0 ] && [ "$(cat "$STATE/installed-sha" 2>/dev/null)" = "$(git -C "$KIT" rev-parse "origin/$REF")" ] \
     && grep -q ' ok ' "$STATE/last-update" 2>/dev/null; then
    result ok "kit already at $(git -C "$KIT" rev-parse --short "origin/$REF"), nothing new"; return 0
  fi
  [ -f "$CONF/update-args" ] && mapfile -t args < "$CONF/update-args"
  log "update from $(git -C "$KIT" rev-parse --short HEAD) to $(git -C "$KIT" rev-parse --short "origin/$REF")"
  record fail "update started, not finished (killed?), see $STATE/update.log"   # stays when the runner is killed too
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
