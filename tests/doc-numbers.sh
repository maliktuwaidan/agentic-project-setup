#!/usr/bin/env bash
# doc-numbers: every Markdown table whose header starts with "| # |" (decisions, checks, overlaps, deadlocks)
# must not repeat a number in its first column. Runs in the always-on CI "changes" job, so Markdown-only
# PRs are checked too. Usage: bash tests/doc-numbers.sh [FILE.md...]   (default: every tracked *.md)
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -gt 0 ]; then files=("$@"); else mapfile -t files < <(git ls-files '*.md'); fi
rc=0
for f in "${files[@]}"; do
  out="$(awk '
    /^\| # \|/ { t = 1; delete seen; next }
    t && !/^\|/ { t = 0 }
    t && /^\|/ {
      split($0, c, "|"); k = c[2]; gsub(/^ +| +$/, "", k)
      if (k ~ /^-+$/ || k == "") next
      if (k in seen) printf "%s:%d: number %s repeats line %d\n", FILENAME, FNR, k, seen[k]
      else seen[k] = FNR
    }' "$f")"
  [ -z "$out" ] || { printf '%s\n' "$out"; rc=1; }
done
[ "$rc" = 0 ] && echo "doc-numbers: ${#files[@]} files, no repeated number"
exit "$rc"
