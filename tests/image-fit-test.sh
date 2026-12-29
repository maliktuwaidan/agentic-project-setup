#!/usr/bin/env bash
# Usage: tests/image-fit-test.sh <kit dir>
# Decision 63: agent-image-fit, installed for real in a temp HOME (needs uv and PyPI), then fed Read results like Claude Code sends them.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; export UV_CACHE_DIR="${UV_CACHE_DIR:-$HOME/.cache/uv}" HOME="$T" XDG_CONFIG_HOME="$T/.config"
unset CLAUDE_CONFIG_DIR AGENT_IMAGE_MAX_TOK
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
# shellcheck disable=SC1091
source "$KIT/bootstrap.sh" >/dev/null 2>&1; set +eE; trap - ERR EXIT
s="$CLAUDE_DIR/settings.json"; mkdir -p "$CLAUDE_DIR" "$BIN_DIR"
echo '{"hooks":{"PostToolUse":[{"matcher":"Read","hooks":[{"type":"command","command":"mine"}]}]}}' > "$s"; chmod 600 "$s"
merge_settings "$s" >/dev/null; chmod 600 "$s"; install_image_fit >/dev/null 2>&1; cp "$s" "$T/1.json"
[ "$(stat -c %a "$s")" = 600 ] && ok "settings.json mode kept" || no "mode"
merge_settings "$s" >/dev/null; install_image_fit >/dev/null 2>&1
cmp -s "$s" "$T/1.json" && ok "a second update changes nothing" || no "not idempotent"
jq -e '[.hooks.PostToolUse[].hooks[].command] | index("mine") != null' "$s" >/dev/null && ok "own Read hook kept" || no "own hook lost"
image_fit_ok && ok "verify passes" || no "verify"
py="$HOME/.local/share/agent-stack/image-fit/bin/python"; fit="$BIN_DIR/agent-image-fit"
pic() { # pic <w> <h> <PNG mode or GIF> [tool]: the hook input for a Read of that picture
  "$py" - "$@" <<'P'
import base64, io, json, sys
from PIL import Image
w, h, mode = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
b = io.BytesIO()
if mode == "GIF":
    a = [Image.new("P", (w, h), c) for c in (1, 2)]; a[0].save(b, "GIF", save_all=True, append_images=a[1:])
else: Image.new(mode, (w, h)).save(b, "PNG")
f = {"base64": base64.b64encode(b.getvalue()).decode(), "type": "image/png", "originalSize": 5, "dimensions": {"originalWidth": w * 2, "originalHeight": h * 2, "displayWidth": w, "displayHeight": h}}
print(json.dumps({"tool_name": sys.argv[4] if len(sys.argv) > 4 else "Read", "tool_input": {"file_path": "/x.png"}, "tool_response": {"type": "image", "file": f}}))
P
}
size() { "$py" -c 'import base64, io, json, sys
from PIL import Image
t = sys.stdin.read()
if not t.strip(): print("same"); sys.exit()
o = json.loads(t)["hookSpecificOutput"]["updatedToolOutput"]; f = o["file"]; i = Image.open(io.BytesIO(base64.b64decode(f["base64"])))
d = f["dimensions"]; assert (d["displayWidth"], d["displayHeight"]) == i.size and f["type"] == "image/jpeg" and i.format == "JPEG" and f["originalSize"] == 5 and o["type"] == "image"
print("%dx%d" % i.size, i.convert("RGB").getpixel((0, 0))[0])'; }
is() { local got; got="$(size)"; [ "$got" = "$2" ] && ok "$1: $got" || no "$1: $got, wanted $2"; }
pic 1280 720 RGB | "$fit" | is "viewport 1280x720" same
pic 1280 800 RGB | "$fit" | is "1280x800, under 15% over the limit" same
pic 1197 1999 RGB | "$fit" | is "a full page" "766x1279 0"
pic 1900 1990 RGB | "$fit" | is "very big: stops at 60% of the width" "1140x1194 0"
pic 1197 1999 RGBA | "$fit" | is "transparent becomes white" "766x1279 255"
pic 1600 1600 GIF | "$fit" | is "animated GIF" same
pic 1197 1999 RGB mcp__claude-in-chrome__computer | "$fit" | is "a browser tool (clicks use its pixels)" same
pic 1197 1999 RGB | AGENT_IMAGE_MAX_TOK=0 "$fit" | is "AGENT_IMAGE_MAX_TOK=0" same
pic 1197 1999 RGB | AGENT_IMAGE_MAX_TOK=abc "$fit" | is "bad limit" same
echo '{"tool_name":"Read","tool_response":{"type":"text","file":{"content":"x"}}}' | "$fit" | is "a text file" same
echo 'not json' | "$fit" | is "bad input" same
pic 1197 1999 RGB | "$fit" | jq -e '.hookSpecificOutput.additionalContext | contains("766x1279") and contains("2394x3998") and contains("agent-image-fit crop")' >/dev/null && ok "note names both sizes and the crop command" || no "note"
"$py" -c 'from PIL import Image; import sys; Image.new("RGB",(1280,3000)).save(sys.argv[1])' "$T/a.png"
[ "$("$fit" crop "$T/a.png" 0 900 1280 700 "$T/b.png")" = "$T/b.png: 1280x700" ] && ok "crop" || no "crop"
"$fit" crop "$T/a.png" 5000 0 10 10 "$T/c.png" >/dev/null 2>&1 && no "crop outside the picture" || ok "crop outside the picture: refused"
grep -q 'pictures keep their size' <<<"$(PILLOW_PY=0.0.1; install_image_fit 2>&1)" && jq -e '[.hooks.PostToolUse[].hooks[].command | select(contains("agent-image-fit"))] == []' "$s" >/dev/null \
  && ok "Pillow does not install: warning, no hook, no failure" || no "Pillow failure"
rm -rf "$T"
exit "$fails"
