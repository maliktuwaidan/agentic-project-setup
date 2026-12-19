#!/usr/bin/env bash
# agent-headless-check: run it before a test or probe that starts a headless `claude -p`.
# Exit 0: logged in. Exit 77 (skip): not logged in, or no claude; says why on stderr.
# CLAUDE_BIN picks the binary (tests).
set -uo pipefail
bin="${CLAUDE_BIN:-claude}"
command -v "$bin" >/dev/null || { echo "skip: no claude binary for a headless run; hand the owner the one-line test" >&2; exit 77; }
"$bin" auth status 2>/dev/null | jq -e '.loggedIn == true' >/dev/null && exit 0
echo "skip: headless claude -p is not logged in here ('claude auth status'); hand the owner the one-line test instead" >&2
exit 77
