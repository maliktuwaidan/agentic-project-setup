#!/usr/bin/env bash
# Usage: tests/update-test.sh <kit dir>
# agent-stack-update: enable/disable (cron and systemd stubs), run, skip, fail, lock, idle check, once a day (temp HOME)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; export T   # exported for the stubs
mkdir -p "$T/stub" "$T/home/.local/bin"
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state"
export TZ=Pacific/Kiritimati LC_ALL=C.UTF-8; unset CLAUDE_CONFIG_DIR   # "today" is server time, not UTC; grep in UTF-8 drops lines with other bytes
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
U="$HOME/.local/bin/agent-stack-update"; ST="$XDG_STATE_HOME/agent-stack"; fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }

# stubs: crontab in a file, systemctl and loginctl log their calls
cat > "$T/stub/crontab" <<'EOF'
#!/bin/sh
f="$T/crontab"
case "$1" in -l) [ -f "$f" ] && cat "$f" || exit 1 ;; -) cat > "$f.new" && mv "$f.new" "$f" ;; esac  # atomic, like crontab
EOF
printf '#!/bin/sh\necho "$*" >> "$T/systemctl.log"\n' > "$T/stub/systemctl"
printf '#!/bin/sh\necho "$*" >> "$T/loginctl.log"\n' > "$T/stub/loginctl"
chmod 755 "$T/stub/"*
export PATH="$T/stub:$PATH"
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
[ -z "${KILL:-}" ] || kill -9 "$PPID"
# like bootstrap, record the installed commit on success only
[ "${STUB_RC:-0}" != 0 ] || git -C "$HOME/agent-stack" rev-parse HEAD > "$XDG_STATE_HOME/agent-stack/installed-sha"
exit "${STUB_RC:-0}"
EOF
git -C "$T/seed" add -A && git -C "$T/seed" commit -qm init && git -C "$T/seed" push -q "$T/origin.git" main
git clone -q "$T/origin.git" "$HOME/agent-stack"
# Claude activity: transcripts of a session and of its subagent, last changed N minutes ago
P="$T/linked"; mkdir -p "$P/s1/subagents" "$HOME/.claude/projects"; ln -s "$P" "$HOME/.claude/projects/p"   # a linked project folder counts too
active() { touch -d "$1 minutes ago" "$P/s1.jsonl"; touch -d "$2 minutes ago" "$P/s1/subagents/agent-1.jsonl"; }
active 90 90
newday() { rm -f "$HOME/ran"; [ ! -f "$ST/last-update" ] || touch -d yesterday "$ST/last-update"; }   # the last run was yesterday
skipped() { [ ! -e "$HOME/ran" ] && grep -q "$1" <<<"$("$U" --status | grep '^last skip: ')"; }
newcommit() { git -C "$T/seed" commit -q --allow-empty -m "c$1" && git -C "$T/seed" push -q "$T/origin.git" main; }
status() { local o; o="$("$U" --status)"; grep -qx "auto-update: $1" <<<"$o"; }   # no early-exit pipe under pipefail

export AGENT_STACK_UPDATE_SCHEDULER=cron
status off && ok "status off at start" || no "status off"
"$U" --enable --no-push-key >/dev/null && grep -q 'agent-stack-update --run' "$T/crontab" && ok "enable writes one cron line" || no "enable cron"
"$U" --enable --no-push-key >/dev/null; [ "$(grep -c agent-stack-update "$T/crontab")" = 1 ] && ok "enable twice: still one line" || no "cron line duplicated"
status cron && ok "status cron" || no "status cron"

"$U" --run; [ "$(cat "$HOME/ran" 2>/dev/null)" = "--no-push-key" ] && grep -q ' ok ' "$ST/last-update" && ok "first run: install.sh with saved args" || no "first run"
newday; "$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'nothing new' "$ST/last-update" && ok "nothing new: install.sh not run" || no "nothing new"

# the installed commit, not the clone HEAD, is what counts
head_sha() { git -C "$HOME/agent-stack" rev-parse HEAD; }
newday; newcommit 1a; old="$(head_sha)"; git -C "$HOME/agent-stack" pull -q; "$U" --run
[ -e "$HOME/ran" ] && [ "$(cat "$ST/installed-sha")" = "$(head_sha)" ] && [ "$old" != "$(head_sha)" ] && ok "clone moved by hand, older commit installed: updated" || no "clone moved by hand"
newday; rm "$ST/installed-sha"; "$U" --run; [ -e "$HOME/ran" ] && ok "no install record: install.sh runs" || no "missing record"
newday; echo garbage > "$ST/installed-sha"; "$U" --run; [ -e "$HOME/ran" ] && ok "garbage install record: install.sh runs" || no "garbage record"

# the real bootstrap main, every step stubbed: the record is written only when all of them passed
boot() { # boot <verify body> [kit clone]
  ( # shellcheck disable=SC1091
    source "$KIT/bootstrap.sh" >/dev/null 2>&1
    for s in on_exit report_choice install_lock check_prereqs install_rtk install_graphify_cli install_security_tools install_browsers \
             install_plugins install_skills install_agents install_config install_permission_mode install_output_style install_image_fit setup_access \
             setup_auto_update setup_token_report prune_backups setup_github; do eval "$s() { :; }"; done
    eval "verify() { $1; }"
    HERE="${2:-$HERE}"
    main
  ) >/dev/null 2>&1
}
echo old > "$ST/installed-sha"; boot false; rc=$?
[ "$rc" != 0 ] && [ "$(cat "$ST/installed-sha")" = old ] && ok "bootstrap failed: install record unchanged" || no "failed bootstrap changed the record (rc $rc)"
boot :; rc=$?
[ "$rc" = 0 ] && [ "$(cat "$ST/installed-sha")" = "$(git -C "$KIT" rev-parse HEAD)" ] && ok "bootstrap passed (a manual install too): full SHA recorded" || no "no install record (rc $rc)"
old="$(head_sha)"; boot 'git -C "$HERE" commit -q --allow-empty -m moved' "$HOME/agent-stack"; rc=$?
[ "$rc" = 0 ] && [ "$old" != "$(head_sha)" ] && [ "$(cat "$ST/installed-sha")" = "$old" ] && ok "clone moved during an install: the commit it started from is recorded" || no "clone moved during an install (rc $rc)"
git -C "$HOME/agent-stack" reset -q --hard "$old"
head_sha > "$ST/installed-sha"

newday; newcommit 1; "$U" --run; [ -e "$HOME/ran" ] && grep -q ' ok ' "$ST/last-update" && ok "new commit: updated" || no "new commit"

lines="$(wc -l < "$ST/update.log")"; rm -f "$HOME/ran"; newcommit 1b; "$U" --run
[ ! -e "$HOME/ran" ] && [ "$(wc -l < "$ST/update.log")" = "$lines" ] && ok "second run on the same day: does nothing" || no "once a day"
"$U" --run --force; [ -e "$HOME/ran" ] && ok "--force runs again on the same day" || no "force same day"

newday; newcommit 2; old="$(cat "$ST/installed-sha")"; STUB_RC=3 "$U" --run; rc=$?
[ "$(cat "$ST/installed-sha")" = "$old" ] && ok "failed install: install record unchanged" || no "record changed by a failed install"
[ "$rc" != 0 ] && grep -q ' fail ' "$ST/last-update" && ok "failed install: exit $rc, last run fail" || no "failed install"
rm -f "$HOME/ran"; "$U" --run; [ ! -e "$HOME/ran" ] && ok "after a failure: no second try on the same day" || no "failure retried the same day"
newday; "$U" --run; [ -e "$HOME/ran" ] && grep -q ' ok ' "$ST/last-update" && ok "after a failure the next day retries" || no "retry after failure"

# the update kills its own runner (like an out-of-memory stop of the whole service)
newday; newcommit 2b; { KILL=1 "$U" --run; } 2>/dev/null; [ -e "$HOME/ran" ] && grep -q ' fail .*not finished' "$ST/last-update" && ok "killed update: recorded as failed" || no "killed update not recorded"
rm -f "$HOME/ran"; "$U" --run; [ ! -e "$HOME/ran" ] && ok "killed update: no second try on the same day" || no "killed update repeated"
newday; "$U" --run; [ -e "$HOME/ran" ] && ok "killed update: installed again the next day" || no "half install taken as good"

newday; newcommit 2c; mv "$T/origin.git" "$T/away.git"; "$U" --run; skipped 'cannot fetch' && ok "offline: skipped" || no "offline"
mv "$T/away.git" "$T/origin.git"; "$U" --run; [ -e "$HOME/ran" ] && ok "offline before: the next try on the same day updates" || no "offline used up the day"

newday; newcommit 3; active 5 90; "$U" --run; skipped 'active in the last 30 minutes' && ok "session active 5 minutes ago: skipped, status says why" || no "active session"
active 90 5; rm -f "$ST/last-skip"; "$U" --run; skipped 'active in the last 30 minutes' && ok "active subagent transcript: skipped" || no "active subagent"
grep -q ' ok ' "$ST/last-update" && ok "a skip keeps the last result" || no "skip replaced the last result"
"$U" --run --force; [ -e "$HOME/ran" ] && ok "--force runs during a session" || no "force"

active 90 90; newday; newcommit 3b; mv "$HOME/.claude/projects" "$T/projects"
"$U" --run; skipped 'cannot read' && ok "no activity folder: skipped" || no "missing activity folder"
mv "$T/projects" "$HOME/.claude/projects"
if [ "$(id -u)" != 0 ]; then   # root reads everything
  rm -f "$ST/last-skip"; chmod 000 "$P/s1/subagents"; "$U" --run; skipped 'cannot read' && ok "unreadable activity: skipped" || no "unreadable activity"
  chmod 755 "$P/s1/subagents"
fi

# an open but idle desktop session: its process runs from .../remote/ccd-cli/<version>
mkdir -p "$HOME/.claude/remote/ccd-cli"; cp "$(command -v sleep)" "$HOME/.claude/remote/ccd-cli/1.0.0"
"$HOME/.claude/remote/ccd-cli/1.0.0" 30 & cpid=$!
active 31 31; "$U" --run; [ -e "$HOME/ran" ] && kill -0 "$cpid" && ok "idle for 31 minutes with an open desktop process: updated" || no "idle update"
[ -z "$("$U" --status | grep '^last skip: ')" ] && ok "a run clears the skip reason" || no "stale skip reason"
kill "$cpid" 2>/dev/null; wait "$cpid" 2>/dev/null

newday; newcommit 4
exec 8>"$ST/update.lock"; flock -n 8
"$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'skip: another update' "$ST/update.log" && ok "lock held: skipped" || no "lock"
exec 8>&-

newday; newcommit 5; REPLACE=1 "$U" --run; rc=$?
[ "$rc" = 0 ] && grep -q ' ok ' "$ST/last-update" && ! grep -q BROKEN "$ST/update.log" && ok "runner replaced during its own run: finishes fine" || no "self replace (rc=$rc)"
install -m 755 "$KIT/update.sh" "$U"

newday; git -C "$HOME/agent-stack" commit -q --allow-empty -m local
"$U" --run; [ ! -e "$HOME/ran" ] && grep -q 'not on origin' "$ST/last-update" && ok "local commits on main: refused" || no "local commits"
git -C "$HOME/agent-stack" reset -q --hard origin/main

hourly='^[0-9]+ \* \* \* \* .*agent-stack-update --run'
grep -Eq "$hourly" "$T/crontab" && ok "cron: hourly" || no "cron not hourly"
printf '5 5 * * * other\n6 6 * * * K\366ln\n7 3 * * * %s --run >/dev/null 2>&1 # agent-stack-update\n' "$U" > "$T/crontab"; "$U" --refresh
grep -Eq "$hourly" "$T/crontab" && grep -qx '5 5 \* \* \* other' "$T/crontab" && LC_ALL=C grep -q 'K.ln' "$T/crontab" && [ "$(wc -l < "$T/crontab")" = 3 ] \
  && ok "refresh rewrites a daily cron line, keeps the others" || no "refresh cron"
printf '5 5 * * * other\n#7 3 * * * %s --run >/dev/null 2>&1 # agent-stack-update\n' "$U" > "$T/crontab"; cp "$T/crontab" "$T/want"
status off && "$U" --refresh && cmp -s "$T/want" "$T/crontab" && ok "cron line commented out: off, refresh leaves it" || no "commented cron line"
"$U" --enable --no-push-key >/dev/null; printf '6 6 * * * K\366ln\n' >> "$T/crontab"
"$U" --disable >/dev/null; LC_ALL=C grep -q 'K.ln' "$T/crontab" && ! grep -q agent-stack-update "$T/crontab" && status off && ok "disable removes the cron line, keeps the others" || no "disable cron"

# crontab -l works once (is it on?), then fails: refresh must not write
cat > "$T/stub/crontab" <<'EOF'
#!/bin/sh
f="$T/crontab"
case "$1" in -l) echo x >> "$f.n"; [ "$(wc -l < "$f.n")" -le 1 ] && cat "$f" || exit 1 ;; -) cat > "$f.new" && mv "$f.new" "$f" ;; esac
EOF
printf '5 5 * * * other\n7 3 * * * %s --run >/dev/null 2>&1 # agent-stack-update\n' "$U" > "$T/crontab"; cp "$T/crontab" "$T/want"
"$U" --refresh; cmp -s "$T/want" "$T/crontab" && ok "crontab not readable: refresh writes nothing" || no "refresh lost cron lines"
: > "$T/crontab"

export AGENT_STACK_UPDATE_SCHEDULER=systemd
"$U" --enable >/dev/null; tm="$XDG_CONFIG_HOME/systemd/user/agent-stack-update.timer"
grep -qx 'OnCalendar=hourly' "$tm" && grep -q "ExecStart=$U --run" "${tm%.timer}.service" && grep -q 'enable --now agent-stack-update.timer' "$T/systemctl.log" \
  && ok "enable writes systemd units" || no "enable systemd"
[ ! -s "$XDG_CONFIG_HOME/agent-stack/update-args" ] && ok "enable without --no-push-key clears saved args" || no "saved args"
echo old > "${tm%.timer}.service"; echo 'OnCalendar=*-*-* 03:00:00' > "$tm"; "$U" --refresh
grep -q ExecStart "${tm%.timer}.service" && grep -qx 'OnCalendar=hourly' "$tm" && ok "refresh rewrites older daily units when on" || no "refresh"
"$U" --disable >/dev/null; [ ! -e "$tm" ] && ok "disable removes units" || no "disable systemd"
"$U" --refresh; [ ! -e "$tm" ] && ! grep -q agent-stack-update "$T/crontab" && ok "refresh does not turn it on" || no "refresh turned it on"

[ "$fails" -eq 0 ] && rm -rf "$T"
[ "$fails" -eq 0 ]
