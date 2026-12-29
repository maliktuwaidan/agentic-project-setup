#!/usr/bin/env bash
# Usage: tests/fetch-src-test.sh <kit dir>
# fetch_src drops git's "refs/tags/X <sha> is not a commit!" stderr line, keeps other stderr lines and git's exit status.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
cat > "$T/bin/git" <<'G'
#!/bin/sh
echo "warning: refs/tags/v1.2 0123abcd is not a commit!" >&2
echo "warning: something else" >&2
exit "${STUB_RC:-0}"
G
chmod +x "$T/bin/git"
eval "$(sed -n '/^fetch_src()/,/^}/p' "$KIT/lib/bootstrap-plugins.sh")"
export PATH="$T/bin:$PATH" SRC_DIR="$T/src"; mkdir -p "$SRC_DIR"
for rc in 0 1; do
  out=$(STUB_RC=$rc fetch_src o/r v1.2 d 2>&1 >/dev/null); st=$?
  case "$out" in *"is not a commit"*) no "rc=$rc tag warning kept";; *) ok "rc=$rc tag warning dropped";; esac
  case "$out" in *"something else"*) ok "rc=$rc other warning kept";; *) no "rc=$rc other warning lost";; esac
  [ "$st" = "$rc" ] && ok "rc=$rc status kept" || no "rc=$rc status $st"
done
exit $fails
