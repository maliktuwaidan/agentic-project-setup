#!/usr/bin/env bash
# Usage: tests/core-rules-test.sh <kit dir>
# ~/.claude/CLAUDE.md update keeps the owner's own lines (temp HOME)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$1"; T="$(mktemp -d)"; export HOME="$T"; unset CLAUDE_CONFIG_DIR
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh" >/dev/null 2>&1
f="$T/CLAUDE.md"; fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
run() { install_core_rules "$f" "$KIT/03-AGENTS.md" >/dev/null 2>&1; }
has() { grep -qxF -- "$1" "$f"; }

rm -f "$f"; run; cmp -s "$f" "$KIT/03-AGENTS.md" && ok "new file is the kit block" || no "new file"

printf 'My own global rule\n' > "$f"; run
has "My own global rule" && has "<!-- agent-stack: end -->" && ok "pre-kit file kept below the block" || no "pre-kit file"

{ printf '<!-- agent-stack: global rules v3 core (old) -->\n# Core rules\nold rule\n@RTK.md\nmine after old kit\n'; } > "$f"; run
has "mine after old kit" && ! has "old rule" && ok "old kit copy: kit text replaced, own lines kept" || no "old kit copy"

{ printf 'mine before\n'; sed 's/Core rules/Core rules OLD/' "$KIT/03-AGENTS.md"; printf 'mine after\n'; } > "$f"; run
has "mine before" && has "mine after" && ! grep -q "Core rules OLD" "$f" && ok "marked block replaced, lines before and after kept" || no "marked block"
cp "$f" "$T/1"; run; cmp -s "$f" "$T/1" && ok "idempotent" || no "not idempotent"
[ "$(grep -c 'agent-stack: end' "$f")" = 1 ] && ok "one kit block" || no "kit block duplicated"
rm -rf "$T"
[ "$fails" -eq 0 ]
