#!/usr/bin/env bash
# Usage: tests/output-style-test.sh <kit dir>
# The reply contract as an output style (decision 60): installed, set once, an owner's choice kept, audited per repo;
# with a claude binary: really sent as system text from the home folder and from a repo (local fake API, no login).
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; export HOME="$T" XDG_CONFIG_HOME="$T/.config"; unset CLAUDE_CONFIG_DIR
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh" >/dev/null 2>&1
set +e   # bootstrap.sh turns it on; a failed check must not end the test
s="$T/.claude/settings.json"; f="$T/.claude/output-styles/agent-stack.md"
run() { install_output_style >/dev/null 2>&1; }
style() { jq -r '.outputStyle' "$s"; }

mkdir -p "$T/.claude"; echo '{"env":{"A":"1"}}' > "$s"; chmod 600 "$s"; run
[ "$(style)" = agent-stack ] && [ "$(jq -r .env.A "$s")" = 1 ] && ok "set when unset, other settings kept" || no "style: $(style)"
[ "$(stat -c %a "$s")" = 600 ] && ok "settings.json mode kept" || no "mode $(stat -c %a "$s")"
cmp -s "$KIT/output-styles/agent-stack.md" "$f" && ok "style file installed" || no "style file"
cp "$s" "$T/1"; run; cmp -s "$s" "$T/1" && [ ! -d "$BACKUP_DIR/output-styles" ] && ok "idempotent" || no "second run changed something"
for v in Default Concise my-style; do
  jq --arg v "$v" '.outputStyle = $v' "$T/1" > "$s"; run; [ "$(style)" = "$v" ] && ok "own style kept: $v" || no "own style $v became $(style)"
done
echo mine > "$f"; run; grep -qx mine "$BACKUP_DIR/output-styles/agent-stack.md" && grep -q 'kit file' "$f" && ok "owner file of the same name backed up" || no "owner file"

# the text: front matter Claude Code needs, every part of the shape, and the pointer in MAIN.md
grep -qx 'keep-coding-instructions: true' "$f" && ok "coding instructions stay" || no "keep-coding-instructions missing"
for w in '\*\*ANSWER\*\*' '\*\*COMPLETED\*\*' '\*\*FINDING\*\*' '\*\*TODO\*\*' '|#|Todo|Description|Class|Action|'; do grep -q -- "$w" "$f" || no "style lacks $w"; done
grep -q '`REPLY.md` in the kit folder' "$KIT/03b-MAIN.md" && grep -q '^# Reply contract (agent-stack)$' "$f" && grep -q 'Reply contract (agent-stack)' "$KIT/03b-MAIN.md" \
  && ok "MAIN.md points to the style by its title" || no "MAIN.md pointer"

# decision 73: the filter for recommendations is in REPLY-4, and the style's own example passes it
r4="$(grep -F -- '- **REPLY-4**' "$f")"; miss=""
for w in '`Recommendation` rows: only High or Medium' 'serve the end goal' 'max 3' 'none the user refused' 'security rows and rows a step asks for stay'; do grep -qF -- "$w" <<<"$r4" || miss="$miss [$w]"; done
[ -z "$miss" ] && ok "REPLY-4 filters recommendations" || no "REPLY-4 lacks$miss"
grep -q '|Recommendation<br>' "$f" && ! grep -q '|Recommendation<br>Low' "$f" && ok "the example has no Low recommendation" || no "example row"

# the audit: on, over budget, and a repo whose own setting turns it off
cp "$T/1" "$s"; mkdir -p "$T/repo/.claude"
audit() { (cd "$T/repo" && python3 "$KIT/token-audit.py" --repo . 2>&1) | grep 'reply style'; }
grep -q PASS <<<"$(audit)" && ok "audit passes: $(audit | tr -s ' ')" || no "audit: $(audit)"
grep -q 'over by' <<<"$(AGENT_TOKEN_BUDGET_REPLY_STYLE=10 audit)" && ok "audit fails over budget" || no "budget not checked"
echo '{"outputStyle":"Explanatory"}' > "$T/repo/.claude/settings.local.json"
grep -q 'WARN.*Explanatory.*settings.local.json' <<<"$(audit)" && ok "repo with its own style warns" || no "repo style: $(audit)"
rm "$T/repo/.claude/settings.local.json"

if command -v claude >/dev/null 2>&1; then
  cat > "$T/api.py" <<'P'
import http.server, json, sys
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("content-length") or 0))
        with open(sys.argv[1] + "/requests", "ab") as f: f.write(body + b"\n")
        self.send_response(400); self.send_header("content-type", "application/json"); self.end_headers()
        self.wfile.write(json.dumps({"type": "error", "error": {"type": "invalid_request_error", "message": "test"}}).encode())
srv = http.server.HTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1] + "/port", "w").write(str(srv.server_port)); srv.serve_forever()
P
  python3 "$T/api.py" "$T" & api=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/port" ] && break; sleep 0.5; done
  mkdir -p "$T/repo/sub"; git init -q "$T/repo"
  for d in "$T" "$T/repo" "$T/repo/sub"; do
    : > "$T/requests"
    (cd "$d" && env -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY=test NO_PROXY=127.0.0.1 no_proxy=127.0.0.1 \
      ANTHROPIC_BASE_URL="http://127.0.0.1:$(cat "$T/port")" timeout 60 claude -p hi </dev/null >/dev/null 2>&1)
    n="$(jq -s '[.[] | select([.system, (.messages[]? | select(.role == "system"))] | tostring | contains("Reply contract (agent-stack)"))] | length' "$T/requests" 2>/dev/null)"
    [ "${n:-0}" -ge 1 ] && ok "claude sends the contract as system text from ${d#"$T"}/" || no "contract not sent from ${d#"$T"}/ ($(wc -l < "$T/requests") requests)"
  done
  kill "$api"
else echo "SKIP no claude binary: the send check did not run"; fi
rm -rf "$T"
echo "fails=$fails"; [ "$fails" -eq 0 ]
