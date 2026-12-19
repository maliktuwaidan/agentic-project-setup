#!/usr/bin/env bash
# Usage: tests/retro-keep-test.sh <kit dir>
# Collected lessons (the /retro inputs) survive an update and a reinstall, and still work after (temp HOME).
# Runs the real install.sh (clone, fast-forward) and the real install_config. Scaffolding only: bootstrap.sh is
# wrapped to run install_config alone, secrets.sh and rtk are stubs. Known gap, reported as GAP: unpushed
# lessons/* branches live only in the kit clone, so a fresh clone loses them.
set -uo pipefail
# No argument once left KIT_SRC empty and the copy below took "/." (the whole root): refuse anything but the kit.
KIT_SRC="$(cd "${1:-}" 2>/dev/null && pwd)" || KIT_SRC=""
[ -n "${1:-}" ] && [ -f "$KIT_SRC/03b-MAIN.md" ] && [ -f "$KIT_SRC/install.sh" ] || { echo "usage: $0 <kit dir> (got '${1:-}')" >&2; exit 2; }
W="$(mktemp -d "${TMPDIR:-/tmp}/retro-keep-test.XXXXXX")"; echo "work dir: $W"
mkdir -p "$W/stub" "$W/home/.local/bin"
export HOME="$W/home" XDG_CONFIG_HOME="$W/home/.config" XDG_STATE_HOME="$W/home/.local/state"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CONFIG_DIR
C="$HOME/.claude"; INBOX="$C/agent-stack/lessons-inbox.md"; KITDIR="$HOME/agent-stack"
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
sum() { sha256sum "$1" | cut -d' ' -f1; }

printf '#!/bin/sh\nexit 0\n' > "$W/stub/rtk"; chmod 755 "$W/stub/rtk"
export PATH="$W/stub:$HOME/.local/bin:$PATH"

# origin = copy of the kit, bootstrap.sh wrapped (test scaffolding)
mkdir -p "$W/seed"; cp -a "$KIT_SRC/." "$W/seed/"; rm -rf "$W/seed/.git"
mv "$W/seed/bootstrap.sh" "$W/seed/bootstrap.real.sh"
cat > "$W/seed/bootstrap.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/bootstrap.real.sh"
install_config
EOF
printf '#!/bin/sh\nexit 0\n' > "$W/seed/secrets.sh"
git init -q -b main "$W/seed" && git -C "$W/seed" add -A && git -C "$W/seed" commit -qm init
git clone -q --bare "$W/seed" "$W/origin.git"
export AGENT_STACK_REPO_URL="$W/origin.git"
runinstall() { local i="$KITDIR/install.sh"; [ -f "$i" ] || i="$KIT_SRC/install.sh"; sh "$i" --no-report >"$W/install.log" 2>&1 || { echo "install.sh failed:"; tail -15 "$W/install.log"; return 1; }; }

echo "== 1. first install (fresh clone)"
sh "$KIT_SRC/install.sh" --no-report >"$W/install.log" 2>&1 || { tail -15 "$W/install.log"; no "first install"; }
[ -f "$INBOX" ] && ok "stack inbox created" || no "stack inbox missing"
A="$HOME/.local/bin/agent-lessons"; [ -x "$A" ] && ok "agent-lessons installed" || no "agent-lessons missing"

echo "== 2. collect old lessons"
e() { printf -- '- %s | gotcha | %s\n  What: %s\n  Rule: %s\n' "$1" "$2" "$3" "$4"; }
{ e 2026-11-01 old-a "old what A" "old rule A"; e 2026-11-02 old-b "old what B" "old rule B"; } >> "$INBOX"
(cd "$KITDIR" && "$A" stack-sync >"$W/sync1.log" 2>&1); BR="$(git -C "$KITDIR" branch --list 'lessons/*' --format='%(refname:short)')"
[ -n "$BR" ] && ok "stack-sync made branch $BR" || no "stack-sync made no branch"
{ e 2026-12-01 new-c "new what C" "new rule C"; e 2026-12-02 new-d "new what D" "new rule D"; } >> "$INBOX"
INBOX_SUM="$(sum "$INBOX")"; BR_SHA="$(git -C "$KITDIR" rev-parse "$BR")"
(cd "$HOME" && "$A" status >"$W/st0.log" 2>&1); grep -qE '^stack +2 ' "$W/st0.log" && ok "inbox has 2 waiting entries" || { cat "$W/st0.log"; no "inbox count before update"; }

PJ="$W/proj"; mkdir -p "$PJ"; git -C "$PJ" init -q -b main
(cd "$PJ" && "$HOME/.local/bin/agent-project-init" --yes >"$W/pi1.log" 2>&1) || { tail -8 "$W/pi1.log"; no "project init"; }
e 2026-11-03 proj-a "proj what A" "proj rule A" >> "$PJ/docs/lessons/inbox.md"
printf '| 2026-10-01 | promoted-x | rule X | ADR 3 |\n' >> "$PJ/docs/lessons/LOG.md"
PI_SUM="$(sum "$PJ/docs/lessons/inbox.md")"; PL_SUM="$(sum "$PJ/docs/lessons/LOG.md")"
mkdir -p "$C/skills/retro"; echo old > "$C/skills/retro/.agent-stack"

echo "== 3. update: new kit commit (also changes the project template inbox header)"
echo "# changed header" >> "$W/seed/project-template/docs/lessons/inbox.md"
echo "<!-- bump -->" >> "$W/seed/03b-MAIN.md"
git -C "$W/seed" commit -qam "update" && git -C "$W/seed" push -q "$W/origin.git" main
runinstall && ok "update ran" || no "update failed"
[ "$(git -C "$KITDIR" log -1 --format=%s)" = update ] && ok "kit fast-forwarded" || no "kit not updated"
[ "$(sum "$INBOX")" = "$INBOX_SUM" ] && ok "stack inbox byte-identical after update" || no "stack inbox CHANGED"
[ "$(git -C "$KITDIR" rev-parse "$BR" 2>/dev/null)" = "$BR_SHA" ] && ok "unpushed lessons branch intact" || no "lessons branch LOST or moved"
grep -q 'old rule A' <<<"$(git -C "$KITDIR" show "$BR:LESSONS-INBOX.md")" && ok "synced entries readable on branch" || no "synced entries not readable"
(cd "$PJ" && "$HOME/.local/bin/agent-project-init" --yes >"$W/pi2.log" 2>&1)
[ "$(sum "$PJ/docs/lessons/inbox.md")" = "$PI_SUM" ] && [ "$(sum "$PJ/docs/lessons/LOG.md")" = "$PL_SUM" ] \
  && ok "project inbox + LOG.md untouched by update and re-init" || no "project lessons CHANGED"
grep -q 'changed header' "$C/templates/product-brand-project/docs/lessons/inbox.md" && ok "template refreshed (template only)" || no "template not refreshed"

echo "== 4. still usable in the next session"
(cd "$PJ" && "$A" status >"$W/st.log" 2>&1); grep -q 'project *1 ' "$W/st.log" && grep -q 'stack *2 ' "$W/st.log" && ok "agent-lessons status counts both inboxes" || { cat "$W/st.log"; no "status counts"; }
sleep 1; (cd "$KITDIR" && "$A" stack-sync >"$W/sync2.log" 2>&1) && [ "$(git -C "$KITDIR" branch --list 'lessons/*' | grep -c .)" = 2 ] && ok "stack-sync works again after update (2 branches)" || { cat "$W/sync2.log"; no "stack-sync after update"; }
[ "$(awk '/^- [0-9]{4}-/{n++} END{print n+0}' "$INBOX")" = 0 ] && ok "inbox emptied only by stack-sync" || no "inbox not emptied"
grep -q retro "$C/agent-stack/MAIN.md" && ok "MAIN.md still points to /retro" || no "MAIN.md lost /retro pointer"

echo "== 5. reinstall with ~/agent-stack removed (fresh clone)"
rm -rf "$KITDIR"; runinstall && ok "reinstall ran" || no "reinstall failed"
[ -f "$INBOX" ] && ok "stack inbox survives reinstall" || no "stack inbox lost"
n="$(git -C "$KITDIR" branch --list 'lessons/*' | grep -c .)"
[ "$n" -ge 1 ] && ok "lessons branches kept ($n)" || echo "GAP  unpushed lessons/* branches are gone after a fresh clone (they lived only in the old clone)"
[ "$(sum "$PJ/docs/lessons/inbox.md")" = "$PI_SUM" ] && ok "project inbox intact" || no "project inbox changed"

echo "== 6. user data inside skills/retro (not a normal case)"
mkdir -p "$C/skills/retro"; echo mine > "$C/skills/retro/my-notes.md"; echo x > "$C/skills/retro/.agent-stack"
mkdir -p "$W/fake/retro"; echo "---" > "$W/fake/retro/SKILL.md"
# shellcheck disable=SC2034  # BACKUP_DIR is read by copy_skill
( . "$KITDIR/bootstrap.real.sh"; BACKUP_DIR="$C/bk"; copy_skill "$W/fake/retro" "test" ) >/dev/null 2>&1
[ -f "$C/skills/retro/my-notes.md" ] && ok "own file in kit-owned skill kept" || echo "NOTE own files inside a kit-owned skill folder are deleted on update (skill is stateless; keep notes elsewhere)"
[ -f "$C/skills/retro/SKILL.md" ] && ok "retro skill reinstalled and present" || no "retro skill missing"

echo; [ "$fails" -eq 0 ] && { echo "ALL CHECKS PASSED"; rm -rf "$W"; } || echo "SOME CHECKS FAILED (work dir kept: $W)"
exit "$fails"
