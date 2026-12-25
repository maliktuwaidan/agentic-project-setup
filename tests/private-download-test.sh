#!/usr/bin/env bash
# Usage: tests/private-download-test.sh <kit dir>
# Every pinned archive is checked and unpacked in a private folder (mode 700), never under a fixed name in /tmp, and the
# folder is gone afterwards. Real fetch_verified, tar and gunzip; stub curl; own archives and pins; temp HOME.
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" TMPDIR="$T/tmp"; unset CLAUDE_CONFIG_DIR XDG_CONFIG_HOME
mkdir -p "$HOME" "$TMPDIR" "$T/src" "$T/dl"
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }

# shellcheck source=/dev/null
source "$KIT/bootstrap.sh" >/dev/null 2>&1; set +eE; trap 'rm -rf "$T"' EXIT; trap - ERR
is_musl() { return 1; }; tool_is() { return 1; }; uv() { :; }
a=x64; [ "$ARCH" = aarch64 ] && a=arm64
nd="node-v$NODE_V-linux-$a"; mkdir -p "$T/src/$nd/bin"
for f in "$nd/bin/node" gitleaks fnox forge lefthook; do printf '#!/bin/sh\necho %s\n' "${f##*/}" > "$T/src/$f"; chmod +x "$T/src/$f"; done
tar -czf "$T/dl/node" -C "$T/src" "$nd"
for f in gitleaks fnox forge; do tar -czf "$T/dl/$f" -C "$T/src" "$f"; done
gzip -c "$T/src/lefthook" > "$T/dl/lefthook"; echo bin > "$T/dl/osv-scanner"; echo bin > "$T/dl/opengrep"
pin() { printf -v "$1_SHA_$ARCH" '%s' "$(sha256sum "$T/dl/$2" | cut -d' ' -f1)"; }
pin NODE node; pin GITLEAKS gitleaks; pin FNOX fnox; pin FORGE forge; pin LEFTHOOK lefthook; pin OSV osv-scanner; pin OPENGREP opengrep

curl() { # curl -fsSL -o <out> <url>
  local n; for n in gitleaks osv-scanner opengrep lefthook fnox forge node; do
    case "$4" in *"/$n"*) cp "$T/dl/$n" "$3"; return ;; esac
  done; return 1
}
# the archive each unpack reads, with the mode of its folder
seen() { local f; for f in "$@"; do case "$f" in /*) [ -f "$f" ] && echo "$(stat -c %a "$(dirname "$f")") $f" >> "$T/seen" ;; esac; done; }
tar() { seen "$@"; command tar "$@"; }
gunzip() { seen "$@"; command gunzip "$@"; }

check() { # check <name> <function> <archives> <installed file>...
  local name="$1" fn="$2" want="$3" f bad; shift 3
  : > "$T/seen"; "$fn" >"$T/out" 2>&1 || no "$name: $fn failed: $(tail -2 "$T/out")"
  bad="$(grep -v "^700 $TMPDIR/." "$T/seen")"
  [ "$(wc -l < "$T/seen")" = "$want" ] && [ -z "$bad" ] && ok "$name: unpacked from a private folder" || no "$name: unpacked from: $(cat "$T/seen")"
  [ -z "$(ls -A "$TMPDIR")" ] && ok "$name: nothing left behind" || no "$name: left $(ls -A "$TMPDIR")"
  for f in "$@"; do [ -x "$f" ] && ok "$name: ${f##*/} installed" || no "$name: ${f##*/} missing"; done
}
check node install_node 1 "$BIN_DIR/node"
check "security tools" install_security_tools 3 "$BIN_DIR/gitleaks" "$BIN_DIR/lefthook" "$BIN_DIR/fnox" "$BIN_DIR/osv-scanner" "$BIN_DIR/opengrep"
check forge install_forge 1 "$BIN_DIR/forge"

# a changed download: refused, nothing installed
rm -f "$BIN_DIR/forge"; echo changed > "$T/dl/forge"; : > "$T/seen"
(install_forge) >"$T/out" 2>&1; rc=$?
[ "$rc" != 0 ] && grep -q 'sha256 mismatch' "$T/out" && [ ! -s "$T/seen" ] && [ ! -e "$BIN_DIR/forge" ] \
  && ok "changed download: refused before the unpack" || no "changed download rc=$rc: $(cat "$T/out")"

# right sha256, but not an archive: a clear stop, nothing left behind
echo broken > "$T/dl/gitleaks"; pin GITLEAKS gitleaks; echo broken > "$T/dl/lefthook"; pin LEFTHOOK lefthook
for n in gitleaks lefthook; do
  rm -rf "${TMPDIR:?}"/*
  (set -e; tool_is() { [ "$1" != "$n" ]; }; install_security_tools) >"$T/out" 2>&1; rc=$?
  [ "$rc" != 0 ] && grep -q "cannot unpack .*$n" "$T/out" && [ -z "$(ls -A "$TMPDIR")" ] \
    && ok "broken $n archive: stops, nothing left behind" || no "broken $n rc=$rc, left '$(ls -A "$TMPDIR")': $(tail -1 "$T/out")"
done
[ "$("$BIN_DIR/lefthook" 2>&1)" = lefthook ] && ok "broken archives: the installed lefthook still runs" || no "the installed lefthook is gone"

# no script or generated workflow names a file directly in /tmp
bad="$(grep -nE '/tmp/[A-Za-z.]' "$KIT"/lib/*.sh "$KIT"/{install,bootstrap,update,project-init,repo-access,mcp-share,secrets}.sh)"
[ -z "$bad" ] && ok "no fixed /tmp name in the install and init scripts" || no "fixed /tmp name: $(cut -c1-140 <<<"$bad")"

echo "fails=$fails"; exit "$fails"
