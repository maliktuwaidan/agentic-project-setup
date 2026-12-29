#!/usr/bin/env bash
# Usage: tests/permission-mode-test.sh <kit dir>
# Permission mode of new sessions (decision 68): bypass by default, auto moved once, own modes kept, --no-bypass, root and
# a managed "off" get auto; with a claude binary: the mode a session really starts in (local fake API, no login).
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; export HOME="$T" XDG_CONFIG_HOME="$T/.config" MANAGED_SETTINGS="$T/managed.json"; unset CLAUDE_CONFIG_DIR
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh" >/dev/null 2>&1
set +e   # bootstrap.sh turns it on; a failed check must not end the test
s="$T/.claude/settings.json"; UID_NOW=1000; mkdir -p "$T/.claude"
id() { if [ "$*" = -u ]; then echo "$UID_NOW"; else command id "$@"; fi; }   # the test may run as root or not
run() { install_permission_mode "${1:-}" >"$T/out" 2>&1; }
fresh() { rm -rf "$XDG_CONFIG_HOME"; echo "$1" > "$s"; }
is() { # is <label> <mode> <warning key: true, false or null>
  local got; got="$(jq -r '"\(.permissions.defaultMode) \(.skipDangerousModePermissionPrompt)"' "$s")"
  if [ "$got" = "$2 $3" ]; then ok "$1"; else no "$1: got $got, want $2 $3"; fi
}
ver() { # ver <label> <PASS|WARN|FAIL> <text>
  local out; out="$( (ok() { echo "PASS $*"; }; warn() { echo "WARN $*"; }; bad() { echo "FAIL $*"; }; verify_permission_mode) 2>&1)"
  if grep -q "^$2 .*$3" <<<"$out"; then ok "verify: $1"; else no "verify: $1: $out"; fi
}

B=bypassPermissions
fresh '{"env":{"A":"1"}}'; chmod 600 "$s"; run; is "new server: bypass, warning accepted" $B true
[ "$(jq -r .env.A "$s")" = 1 ] && [ "$(stat -c %a "$s")" = 600 ] && ok "other settings and file mode kept" || no "settings or mode changed"
grep -q -- '--no-bypass' "$T/out" && ok "the install says it and how to turn it off" || no "no notice"
ver "bypass" PASS "warning accepted"
cp "$s" "$T/1"; run; cmp -s "$s" "$T/1" && ok "idempotent" || no "second run changed something"
jq '.permissions.defaultMode = "auto"' "$T/1" > "$s"; run; is "auto set after the move is kept" auto true
ver "own auto" WARN "yours"
run on; is "--bypass sets it again" $B true
fresh '{"permissions":{"defaultMode":"auto"}}'; run; is "the kit's old default auto moves once" $B true
for m in default acceptEdits plan dontAsk; do fresh "{\"permissions\":{\"defaultMode\":\"$m\"}}"; run; is "own mode kept: $m" $m null; done
ver "own mode" WARN "yours"
fresh "{\"permissions\":{\"defaultMode\":\"$B\"},\"skipDangerousModePermissionPrompt\":false}"; run; is "own false for the warning kept" $B false
ver "warning not accepted" WARN "not accepted"

fresh '{}'; run; run off; is "--no-bypass: auto, warning key gone" auto null
run; is "--no-bypass is kept on the next update" auto null
ver "--no-bypass" PASS "no-bypass"
fresh '{}'; run off; is "new server with --no-bypass" auto null
fresh '{"permissions":{"defaultMode":"plan"},"skipDangerousModePermissionPrompt":true}'; run off; is "--no-bypass leaves an own mode alone" plan true

UID_NOW=0
fresh '{}'; run; is "root: auto" auto null
ver "root" PASS "as root"
fresh "{\"permissions\":{\"defaultMode\":\"$B\"},\"skipDangerousModePermissionPrompt\":true}"
ver "root with bypass" FAIL "as root"
run; is "root with bypass is repaired" auto null
fresh '{}'; run on; is "root with --bypass: still auto" auto null
UID_NOW=1000
run; is "same settings, later not root: moves to bypass" $B true
echo '{"permissions":{"disableBypassPermissionsMode":"disable"}}' > "$MANAGED_SETTINGS"
fresh '{}'; run; is "turned off by managed settings: auto" auto null
rm "$MANAGED_SETTINGS"
fresh '{"permissions":{"disableBypassPermissionsMode":"disable"}}'; run; is "turned off in own settings: auto" auto null

# what a session really starts in: as this user, and as an ordinary user when the test runs as root
if command -v claude >/dev/null 2>&1; then
  cat > "$T/api.py" <<'P'
import http.server, json, sys
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        self.rfile.read(int(self.headers.get("content-length") or 0))
        self.send_response(400); self.send_header("content-type", "application/json"); self.end_headers()
        self.wfile.write(json.dumps({"type": "error", "error": {"type": "invalid_request_error", "message": "test"}}).encode())
srv = http.server.HTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1] + "/port", "w").write(str(srv.server_port)); srv.serve_forever()
P
  python3 "$T/api.py" "$T" & api=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/port" ] && break; sleep 0.5; done
  start() { # start [prefix...]: the mode in the session's first event, or the refusal
    local h; h="$(mktemp -d)"; mkdir -p "$h/.claude" "$h/w"; cp "$s" "$h/.claude/"; chmod -R a+rwX "$h"
    (cd "$h/w" && "$@" env -i PATH="$PATH" HOME="$h" ANTHROPIC_API_KEY=test NO_PROXY=127.0.0.1 \
      ANTHROPIC_BASE_URL="http://127.0.0.1:$(cat "$T/port")" timeout 60 claude -p hi --output-format stream-json --verbose </dev/null 2>&1) \
      | grep -oE '"permissionMode":"[^"]*"|cannot be used with root' | sort -u
    rm -rf "$h"
  }
  real="$(command id -u)"; as=(); [ "$real" != 0 ] || as=(setpriv --reuid=65534 --regid=65534 --clear-groups)
  fresh '{}'; run; got="$(start "${as[@]}")"
  [ "$got" = "\"permissionMode\":\"$B\"" ] && ok "a real session starts in bypass" || no "a real session starts in: $got"
  if [ "$real" = 0 ]; then
    got="$(start)"; [ "$got" = "cannot be used with root" ] && ok "as root a real session refuses these settings (why root gets auto)" || no "root now starts in: $got (the root rule may go)"
    UID_NOW=0; fresh '{}'; run; got="$(start)"; [ "$got" = '"permissionMode":"auto"' ] && ok "as root a real session starts in auto" || no "root session: $got"
  fi
  kill "$api"
else echo "SKIP no claude binary: the real start did not run"; fi
rm -rf "$T"
echo "fails=$fails"; [ "$fails" -eq 0 ]
