#!/usr/bin/env bash
# Usage: tests/update-test.sh <kit dir>
# agent-stack-update: enable/disable (cron and systemd stubs), run, skip, fail, lock, busy session (temp HOME)
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T=/tmp/update-test
rm -rf /tmp/update-test; mkdir -p "$T/stub" "$T/home/.local/bin"
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
U="$HOME/.local/bin/agent-stack-update"; ST="$XDG_STATE_HOME/agent-stack"; fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }

# stubs: crontab in a file, systemctl and loginctl log their calls, a fake claude session
cat > "$T/stub/crontab" <<'EOF'
#!/bin/sh
f=/tmp/update-test/crontab
case "$1" in -l) [ -f "$f" ] && cat "$f" || exit 1 ;; -) cat > "$f.new" && mv "$f.new" "$f" ;; esac  # atomic, like crontab
EOF
printf '#!/bin/sh\necho "$*" >> /tmp/update-test/systemctl.log\n' > "$T/stub/systemctl"
printf '#!/bin/sh\necho "$*" >> /tmp/update-test/loginctl.log\n' > "$T/stub/loginctl"
printf '#!/bin/sh\nsleep 30\n' > "$T/stub/claude"
chmod 755 "$T/stub/"*
export PATH="$T/stub:$PATH"
export AGENT_STACK_UPDATE_BUSY='^/bin/sh /tmp/update-test/stub/claude'   # only the fake session, not the Claude running this test
install -m 755 "$KIT/update.sh" "$U"

# a kit origin whose install.sh fast-forwards like the real one and records its arguments
git init -q --bare -b main "$T/origin.git"
git init -q -b main "$T/seed"
cat > "$T/seed/install.sh" <<'EOF'
#!/bin/sh
git -C "$HOME/agent-stack" merge -q --ff-only origin/main || exit 9
echo "$*" > "$HOME/ran"
# like bootstrap, replace the running agent-stack-update (here in place, the worst case)
[ -z "${REPLACE:-}" ] || yes 'echo BROKEN; exit 7' | head -n 500 > "$HOME/.local/bin/agent-stack-update"
exit "${STUB_RC:-0}"
EOF
git -C "$T/seed" add -A && git -C "$T/seed" commit -qm init && git -C "$T/seed" push -q "$T/origin.git" main
git clone -q "$T/origin.git" "$HOME/agent-stack"
newcommit() { git -C "$T/seed" commit -q --allow-empty -m "c$1" && git -C "$T/seed" push -q "$T/origin.git" main; }
status() { local o; o="$("$U" --status)"; printf '%s\n' "$o" | grep -qx "auto-update: $1"; }   # no early-exit pipe under pipefail

export AGENT_STACK_UPDATE_SCHEDULER=cron
status off && ok "status off at start" || no "status off"
"$U" --enable --no-push-key >/dev/null && grep -q 'agent-stack-update --run' "$T/crontab" && ok "enable writes one cron line" || no "enable cron"
"$U" --enable --no-push-key >/dev/null; [ "$(grep -c agent-stack-update "$T/crontab")" = 1 ] && ok "enable twice: still one line" || no "cron line duplicated"
status cron && ok "status cron" || no "status cron"

"$U" --run; [ "$(cat "$HOME/ran" 2>/dev/null)" = "--no-push-key" ] && grep -q ' ok ' "$ST/last-update" && ok "first run: install.sh with saved args" || no "first run"
rm -f "$HOME/ran"; "$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'nothing new' "$ST/last-update" && ok "nothing new: install.sh not run" || no "nothing new"

newcommit 1; "$U" --run; [ -e "$HOME/ran" ] && grep -q ' ok ' "$ST/last-update" && ok "new commit: updated" || no "new commit"

rm -f "$HOME/ran"; newcommit 2; STUB_RC=3 "$U" --run; rc=$?
[ "$rc" != 0 ] && grep -q ' fail ' "$ST/last-update" && ok "failed install: exit $rc, last run fail" || no "failed install"
rm -f "$HOME/ran"; "$U" --run; [ -e "$HOME/ran" ] && grep -q ' ok ' "$ST/last-update" && ok "after a failure the next run retries" || no "retry after failure"

rm -f "$HOME/ran"; newcommit 3; "$T/stub/claude" >/dev/null 2>&1 & cpid=$!; sleep 0.3
"$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'skip: a Claude session' "$ST/update.log" && ok "busy: skipped while a session runs" || no "busy skip"
"$U" --run --force; [ -e "$HOME/ran" ] && ok "--force runs during a session" || no "force"
pkill -P "$cpid" 2>/dev/null; kill "$cpid" 2>/dev/null; wait "$cpid" 2>/dev/null

rm -f "$HOME/ran"; newcommit 4
exec 8>"$ST/update.lock"; flock -n 8
"$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'skip: another update' "$ST/update.log" && ok "lock held: skipped" || no "lock"
exec 8>&-

rm -f "$HOME/ran"; newcommit 5; REPLACE=1 "$U" --run; rc=$?
[ "$rc" = 0 ] && grep -q ' ok ' "$ST/last-update" && ! grep -q BROKEN "$ST/update.log" && ok "runner replaced during its own run: finishes fine" || no "self replace (rc=$rc)"
install -m 755 "$KIT/update.sh" "$U"

rm -f "$HOME/ran"; git -C "$HOME/agent-stack" commit -q --allow-empty -m local
"$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'not on origin' "$ST/last-update" && ok "local commits on main: refused" || no "local commits"
git -C "$HOME/agent-stack" reset -q --hard origin/main

"$U" --disable >/dev/null; ! grep -q agent-stack-update "$T/crontab" && status off && ok "disable removes the cron line" || no "disable cron"

export AGENT_STACK_UPDATE_SCHEDULER=systemd
"$U" --enable >/dev/null; tm="$XDG_CONFIG_HOME/systemd/user/agent-stack-update.timer"
grep -q 'OnCalendar' "$tm" && grep -q "ExecStart=$U --run" "${tm%.timer}.service" && grep -q 'enable --now agent-stack-update.timer' "$T/systemctl.log" \
  && ok "enable writes systemd units" || no "enable systemd"
[ ! -s "$XDG_CONFIG_HOME/agent-stack/update-args" ] && ok "enable without --no-push-key clears saved args" || no "saved args"
echo old > "${tm%.timer}.service"; "$U" --refresh; grep -q ExecStart "${tm%.timer}.service" && ok "refresh rewrites units when on" || no "refresh"
"$U" --disable >/dev/null; [ ! -e "$tm" ] && ok "disable removes units" || no "disable systemd"
"$U" --refresh; [ ! -e "$tm" ] && ok "refresh does not turn it on" || no "refresh turned it on"

[ "$fails" -eq 0 ] && rm -rf /tmp/update-test
[ "$fails" -eq 0 ]
