#!/usr/bin/env bash
# Usage: tests/install-tty-test.sh <kit dir>
# install.sh hands bootstrap the terminal only when piped (curl | sh); </dev/null keeps it off, so no prompt waits.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" AGENT_STACK_REPORT=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
command -v script >/dev/null || { echo "FAIL script (util-linux) missing"; exit 1; }

# a kit clone whose bootstrap.sh records whether its stdin is a terminal
git init -q -b main "$T/seed"
printf '#!/usr/bin/env bash\nif [ -t 0 ]; then echo tty; else echo none; fi > "%s/seen"\n' "$T" > "$T/seed/bootstrap.sh"
git -C "$T/seed" add -A && git -C "$T/seed" commit -qm init && git clone -q "$T/seed" "$T/kit"
export AGENT_STACK_DIR="$T/kit" AGENT_STACK_REF=main

run() { # run <shell line> in a pseudo-terminal, so /dev/tty opens; prints what bootstrap saw
  rm -f "$T/seen"; script -qec "$1" /dev/null >/dev/null 2>&1; cat "$T/seen" 2>/dev/null || echo missing
}
[ "$(run "sh $KIT/install.sh </dev/null")" = none ] && ok "</dev/null: bootstrap gets no terminal" || no "</dev/null: bootstrap got a terminal (a prompt would wait)"
[ "$(run "cat $KIT/install.sh | sh")" = tty ] && ok "piped: bootstrap gets the terminal" || no "piped: bootstrap got no terminal"

# an untracked folder in the clone (app worktrees) is no local change; an edited kit file is
mkdir -p "$T/kit/.claude/worktrees/w" && touch "$T/kit/.claude/worktrees/w/f"
[ "$(run "sh $KIT/install.sh </dev/null")" = none ] && ok "untracked folder: install goes on" || no "untracked folder: install refused"
echo x >> "$T/kit/bootstrap.sh"
[ "$(run "sh $KIT/install.sh </dev/null")" = missing ] && ok "edited kit file: install refuses" || no "edited kit file: install went on"

# one install per server (they share the source cache): a second bootstrap waits for the lock, then fails
if command -v flock >/dev/null; then
  lock() { ( . "$KIT/bootstrap.sh"; install_lock "$1" ) >"$T/lock.out" 2>&1; }
  mkdir -p "$T/home/.local/share/agent-stack"; exec 8>"$T/home/.local/share/agent-stack/install.lock"; flock -n 8
  if lock 1; then no "second install ran while the lock was held"
  elif grep -q 'still running' "$T/lock.out"; then ok "lock held: second install waits, then fails"
  else no "lock held: $(cat "$T/lock.out")"; fi
  exec 8>&-
  lock 1 && ok "lock free: install goes on" || no "free lock refused: $(cat "$T/lock.out")"
fi

exit "$fails"
