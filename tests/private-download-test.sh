#!/usr/bin/env bash
# Usage: tests/private-download-test.sh <kit dir> [root-unpack]
# Every pinned archive is checked and unpacked in a private folder (mode 700), never under a fixed name in /tmp, and the
# folder is gone afterwards, also when a download is refused or fails. The archive's file owners are not restored.
# Real fetch_verified, tar and gunzip; stub curl; own archives and pins; temp HOME.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" TMPDIR="$T/tmp"; unset CLAUDE_CONFIG_DIR XDG_CONFIG_HOME
mkdir -p "$HOME" "$TMPDIR" "$T/src" "$T/dl"
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }

# shellcheck source=/dev/null
source "$KIT/bootstrap.sh" >/dev/null 2>&1; set +eE; trap 'rm -rf "$T"' EXIT; trap - ERR

# as root, tar restores the archive's owners unless told not to: real tar here, before the stubs. tests/distro.sh runs
# only this part (2nd argument root-unpack), so it needs no more than busybox has: no tar --owner, the file is chowned.
root_unpack() {
  local t u rc
  [ "$(id -u)" = 0 ] || { echo "SKIP unpack as root: uid $(id -u) cannot restore owners, the tar stub stands in"; return; }
  for t in tar gzip sha256sum stat chown; do command -v "$t" >/dev/null || { echo "SKIP unpack as root: no $t"; return; }; done
  mkdir "$T/owned"; echo x > "$T/src/owned"
  chown 1234:1234 "$T/src/owned" && tar -czf "$T/dl/owned" -C "$T/src" owned || { no "as root: cannot make another user's archive"; return; }
  (curl() { cp "$T/dl/owned" "$3"; }; unpack_verified http://h/owned "$(sha256sum "$T/dl/owned" | cut -d' ' -f1)" "$T/owned") >"$T/out" 2>&1; rc=$?
  u="$(stat -c %u "$T/owned/owned" 2>/dev/null)"
  [ "$rc" = 0 ] && [ "$u" = 0 ] && ok "as root: unpacked files are root's, not the archive owner's" || no "as root: owner '$u': $(tail -1 "$T/out")"
}
root_unpack
[ "${2:-}" != root-unpack ] || { echo "fails=$fails"; exit "$fails"; }

is_musl() { return 1; }; tool_is() { return 1; }; uv() { :; }
a=x64; [ "$ARCH" = aarch64 ] && a=arm64
nd="node-v$NODE_V-linux-$a"; gd="gh_${GH_V}_linux_${a/x64/amd64}"; mkdir -p "$T/src/$nd/bin" "$T/src/$gd/bin"
for f in "$nd/bin/node" "$gd/bin/gh" gitleaks fnox forge lefthook; do printf '#!/bin/sh\necho %s\n' "${f##*/}" > "$T/src/$f"; chmod +x "$T/src/$f"; done
pack() { tar --owner=1234 --group=1234 -czf "$T/dl/$1" -C "$T/src" "$2"; }   # another user's files
pack node "$nd"; pack gh "$gd"; for f in gitleaks fnox forge; do pack "$f" "$f"; done
gzip -c "$T/src/lefthook" > "$T/dl/lefthook"; echo bin > "$T/dl/osv-scanner"; echo bin > "$T/dl/opengrep"
pin() { printf -v "$1_SHA_$ARCH" '%s' "$(sha256sum "$T/dl/$2" | cut -d' ' -f1)"; }
pin NODE node; pin GH gh; pin GITLEAKS gitleaks; pin FNOX fnox; pin FORGE forge; pin LEFTHOOK lefthook; pin OSV osv-scanner; pin OPENGREP opengrep

curl() { # curl -fsSL -o <out> <url>
  local n; for n in gitleaks osv-scanner opengrep lefthook fnox forge node gh; do
    case "$4" in *"/$n"*) cp "$T/dl/$n" "$3"; return ;; esac
  done; return 1
}
# the archive each unpack reads, with the mode of its folder
seen() { local f; for f in "$@"; do case "$f" in /*) [ -f "$f" ] && echo "$(stat -c %a "$(dirname "$f")") $f" >> "$T/seen" ;; esac; done; }
tar() { seen "$@"; command tar --same-owner "$@"; }   # root's default: restores the owners unless told not to (fails for a normal user)
gunzip() { seen "$@"; command gunzip "$@"; }

check() { # check <name> <function> <archives> <installed file>...
  local name="$1" fn="$2" want="$3" f bad; shift 3
  : > "$T/seen"; ("$fn") >"$T/out" 2>&1 || no "$name: $fn failed: $(tail -2 "$T/out")"
  bad="$(grep -v "^700 $TMPDIR/." "$T/seen")"
  [ "$(wc -l < "$T/seen")" = "$want" ] && [ -z "$bad" ] && ok "$name: unpacked from a private folder" || no "$name: unpacked from: $(cat "$T/seen")"
  [ -z "$(ls -A "$TMPDIR")" ] && ok "$name: nothing left behind" || no "$name: left $(ls -A "$TMPDIR")"
  for f in "$@"; do [ -x "$f" ] && [ -O "$f" ] && ok "$name: ${f##*/} installed, own file" || no "$name: ${f##*/} missing or another user's"; done
}
check node install_node 1 "$BIN_DIR/node"
check gh install_gh 1 "$BIN_DIR/gh"
check "security tools" install_security_tools 3 "$BIN_DIR/gitleaks" "$BIN_DIR/lefthook" "$BIN_DIR/fnox" "$BIN_DIR/osv-scanner" "$BIN_DIR/opengrep"
check forge install_forge 1 "$BIN_DIR/forge"

stops() { # stops <name> <tool> <message>: the install of the tool stops with the message, nothing left behind
  local n="$2" fn=install_security_tools rc; case "$n" in gh|forge) fn="install_$n" ;; esac
  rm -rf "${TMPDIR:?}"/*
  (set -e; tool_is() { [ "$1" != "$n" ]; }; "$fn") >"$T/out" 2>&1; rc=$?
  [ "$rc" != 0 ] && grep -q "$3" "$T/out" && [ -z "$(ls -A "$TMPDIR")" ] \
    && ok "$1: stops, nothing left behind" || no "$1 rc=$rc, left '$(ls -A "$TMPDIR")': $(tail -1 "$T/out")"
}
# right sha256, but not an archive
for n in gitleaks lefthook gh; do
  echo broken > "$T/dl/$n"; pin "${n^^}" "$n"; stops "broken $n archive" "$n" "cannot unpack .*$n"
done
[ "$("$BIN_DIR/lefthook" 2>&1)" = lefthook ] && ok "broken archives: the installed lefthook still runs" || no "the installed lefthook is gone"

# a changed download, and one that fails: refused before the unpack, nothing installed
for n in gitleaks lefthook osv-scanner gh forge; do
  rm -f "$BIN_DIR/$n"; : > "$T/seen"
  echo changed > "$T/dl/$n"; stops "changed $n download" "$n" 'sha256 mismatch'
  rm "$T/dl/$n"; stops "failed $n download" "$n" 'cannot download'
  [ ! -s "$T/seen" ] && [ ! -e "$BIN_DIR/$n" ] && ok "$n: refused before the unpack" || no "$n: unpacked or installed: $(cat "$T/seen")"
done

# one 503 does not stop an install: real curl, a local server that answers 503 to every first try (requests 1, 3, ...)
cat > "$T/flaky.py" <<'PY'
import http.server
class H(http.server.BaseHTTPRequestHandler):
    n = 0
    def do_GET(self):
        H.n += 1
        self.send_response(503 if H.n % 2 else 200); self.end_headers()
        self.wfile.write(b"down\n" if H.n % 2 else b"good\n")
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H); print(s.server_port, flush=True)
s.serve_forever()
PY
exec 3< <(exec python3 "$T/flaky.py"); srv=$!; read -r -t 20 port <&3
(unset -f curl; export no_proxy=127.0.0.1; fetch_verified "http://127.0.0.1:$port/x" "$(echo good | sha256sum | cut -d' ' -f1)" "$T/got") >"$T/out" 2>&1
[ "$(cat "$T/got" 2>/dev/null)" = good ] && ok "a 503 is tried again" || no "one 503 stops the download: $(tail -1 "$T/out")"
(unset -f curl; export no_proxy=127.0.0.1; run_installer "http://127.0.0.1:$port/x" cat) >"$T/out" 2>&1
[ "$(tail -1 "$T/out")" = good ] && ! grep -q down "$T/out" && ok "an install script is tried again after a 503" || no "one 503 stops the install script: $(tail -1 "$T/out")"
kill "$srv"

# an install script (uv, Claude Code) that cannot be downloaded, or that fails, stops the install; nothing left behind
rm -rf "${TMPDIR:?}"/*; printf 'echo "ran $1"\ncat\nexit 3\n' > "$T/dl/node"   # cat: it must not read the input of the install
(set -e; run_installer http://h/none sh; echo went on) >"$T/out" 2>&1; rc=$?
[ "$rc" != 0 ] && grep -q 'cannot download' "$T/out" && ! grep -q 'went on' "$T/out" && [ -z "$(ls -A "$TMPDIR")" ] \
  && ok "failed install script download: stops, nothing left behind" || no "failed install script download: rc=$rc, $(tail -1 "$T/out")"
(set -e; run_installer http://h/node sh stable; echo went on) >"$T/out" 2>&1 <<<"input of the install"; rc=$?
[ "$rc" = 3 ] && [ "$(cat "$T/out")" = "ran stable" ] && [ -z "$(ls -A "$TMPDIR")" ] \
  && ok "install script: gets its argument, its failure stops the install" || no "failing install script: rc=$rc, $(tail -1 "$T/out")"
bad="$(grep -nE '^[^#]*curl .*\| *(ba)?sh' "$KIT"/lib/bootstrap*.sh "$KIT/bootstrap.sh")"
[ -z "$bad" ] && ok "no install script goes from curl straight into a shell" || no "piped install script, no retry: $bad"
bad="$(grep -nE '^[^#]*curl .* -o ' "$KIT"/lib/bootstrap*.sh | grep -vE -- '--retry ([6-9]|1[0-9]) --retry-connrefused ')"
[ -z "$bad" ] && ok "every install download outlasts an outage of about a minute (6 retries or more, also when the connection is refused)" || no "too few retries: $bad"

# no script or generated workflow names a file directly in /tmp, and no test works in a fixed folder there
bad="$(grep -nE '/tmp/[A-Za-z.]' "$KIT"/lib/*.sh "$KIT"/{install,bootstrap,update,project-init,repo-access,mcp-share,secrets}.sh)"
[ -z "$bad" ] && ok "no fixed /tmp name in the install and init scripts" || no "fixed /tmp name: $(cut -c1-140 <<<"$bad")"
bad="$(cd "$KIT" && grep -lE '/tmp/[a-z0-9-]+-test|(T=|rm -rf |mkdir -p )"?/tmp' tests/*)"
[ -z "$bad" ] && ok "no test works in a fixed /tmp folder" || no "fixed /tmp folder in: $(tr '\n' ' ' <<<"$bad")"

echo "fails=$fails"; exit "$fails"
