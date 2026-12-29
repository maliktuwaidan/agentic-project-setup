#!/usr/bin/env bash
# Usage: tests/headless-check-test.sh <kit dir>
# agent-headless-check: 0 when headless claude is logged in, 77 (skip) with a reason when not, or when there is no claude (stub claude)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
stub() { printf '#!/bin/sh\n[ "$1 $2" = "auth status" ] && echo %s\n' "'{\"loggedIn\": $1}'" > "$T/claude"; chmod +x "$T/claude"; }

stub true; out="$(CLAUDE_BIN="$T/claude" bash "$KIT/headless-check.sh" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "logged in: exit 0, silent" || no "logged in rc=$rc: $out"
stub false; out="$(CLAUDE_BIN="$T/claude" bash "$KIT/headless-check.sh" 2>&1)"; rc=$?
[ "$rc" = 77 ] && grep -q '^skip: headless claude -p is not logged in' <<<"$out" && ok "not logged in: skip 77 with reason" || no "not logged in rc=$rc: $out"
out="$(CLAUDE_BIN="$T/none" bash "$KIT/headless-check.sh" 2>&1)"; rc=$?
[ "$rc" = 77 ] && grep -q '^skip: no claude' <<<"$out" && ok "no claude: skip 77" || no "no claude rc=$rc: $out"

echo "fails=$fails"; [ "$fails" = 0 ]
