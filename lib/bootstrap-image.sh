#!/usr/bin/env bash
# agent-stack bootstrap part: smaller pictures for the model (decision 63). Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2154  # shared variables live in bootstrap.sh and the other parts

# agent-image-fit: PostToolUse hook on Read, and the crop command. Pillow lives in its own venv; no Pillow: no hook, only a warning.
# shellcheck disable=SC2016  # expanded by the hook's shell, not here
IMAGE_HOOK_CMD='"$HOME/.local/bin/agent-image-fit"'

image_hook() { # image_hook <settings.json> <on|off>: runs after merge_settings; your own hooks stay
  jq --arg cmd "$IMAGE_HOOK_CMD" --arg on "$2" '.hooks.PostToolUse = ((.hooks.PostToolUse // [])
      | map(select((.hooks // []) | map(.command // "") | any(contains("bin/agent-image-fit")) | not)))
    + (if $on == "on" then [{"matcher":"Read","hooks":[{"type":"command","command":$cmd,"timeout":20}]}] else [] end)' "$1" > "$1.tmp" \
    && cat "$1.tmp" > "$1" && rm -f "$1.tmp"   # cat keeps the file mode
}

install_image_fit() {
  local venv="$HOME/.local/share/agent-stack/image-fit" s="$CLAUDE_DIR/settings.json"
  if [ "$("$venv/bin/python" -c 'import PIL; print(PIL.__version__)' 2>/dev/null)" != "$PILLOW_PY" ]; then
    log "installing Pillow $PILLOW_PY for agent-image-fit"
    uv venv -q --clear --python "$GRAPHIFY_PYREQ" "$venv" && uv pip install -q --only-binary :all: --python "$venv/bin/python" "pillow==$PILLOW_PY" \
      || { image_hook "$s" off; warn "Pillow $PILLOW_PY did not install: pictures keep their size (agent-image-fit off)"; return 0; }
  fi
  sed "1s|.*|#!$venv/bin/python|" "$HERE/image-fit.py" > "$BIN_DIR/agent-image-fit"
  chmod 755 "$BIN_DIR/agent-image-fit"
  image_hook "$s" on
  log "agent-image-fit: big pictures opened with Read are shrunk (AGENT_IMAGE_MAX_TOK, 0 = off)"
}

image_fit_ok() { # verify: the hook is there once, and a big picture comes back smaller
  local out
  jq -e '[.hooks.PostToolUse[]? | select(.matcher == "Read") | .hooks[]?.command | select(contains("bin/agent-image-fit"))] | length == 1' "$CLAUDE_DIR/settings.json" >/dev/null || return 1
  out="$("$HOME/.local/share/agent-stack/image-fit/bin/python" -c 'import base64, io, json
from PIL import Image
b = io.BytesIO(); Image.new("RGB", (1200, 2000), "white").save(b, "PNG")
print(json.dumps({"tool_name": "Read", "tool_response": {"type": "image", "file": {"base64": base64.b64encode(b.getvalue()).decode(), "type": "image/png"}}}))' \
    | AGENT_IMAGE_MAX_TOK=1300 "$BIN_DIR/agent-image-fit")"
  jq -e '.hookSpecificOutput.updatedToolOutput.file.dimensions.displayWidth < 1200' >/dev/null 2>&1 <<<"$out"
}
