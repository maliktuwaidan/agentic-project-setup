#!/usr/bin/env bash
# agent-stack bootstrap part: the reply contract as an output style (decision 60). Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2154  # shared variables live in bootstrap.sh and the other parts

# Kit file ~/.claude/output-styles/agent-stack.md; an owner file of the same name is backed up.
# outputStyle is set only when you have none ("Default" is a choice too): yours wins, and MAIN.md section 6 then points to the file.
install_output_style() {
  local dest="$CLAUDE_DIR/output-styles/agent-stack.md" s="$CLAUDE_DIR/settings.json"
  mkdir -p "$CLAUDE_DIR/output-styles"
  if [ -f "$dest" ] && ! grep -q '<!-- agent-stack: kit file' "$dest"; then
    mkdir -p "$BACKUP_DIR/output-styles"; mv "$dest" "$BACKUP_DIR/output-styles/"
    warn "moved user-owned output style agent-stack.md to $BACKUP_DIR/output-styles/"
  fi
  install -m 644 "$HERE/output-styles/agent-stack.md" "$dest"
  [ -f "$s" ] || echo '{}' > "$s"
  if jq -e '.outputStyle == null' "$s" >/dev/null; then
    cp -p "$s" "$s.tmp"   # keeps the file mode (600 with shared MCP servers)
    jq '.outputStyle = "agent-stack"' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
  fi
  log "output style agent-stack (reply contract) -> $dest"
}

verify_output_style() { # uses ok, bad, warn and chk of verify()
  local cur
  chk "output style agent-stack installed" cmp_file "$HERE/output-styles/agent-stack.md" "$CLAUDE_DIR/output-styles/agent-stack.md"
  cur="$(jq -r '.outputStyle // "none"' "$CLAUDE_DIR/settings.json" 2>/dev/null)"
  case "$cur" in
    agent-stack) ok "reply contract on (outputStyle agent-stack)" ;;
    none) bad "no outputStyle: run $HERE/install.sh" ;;
    *) warn "outputStyle '$cur' (yours): the reply contract is only read from MAIN.md's pointer; for every request set outputStyle to agent-stack" ;;
  esac
}
cmp_file() { [ -f "$2" ] && [ "$(<"$1")" = "$(<"$2")" ]; }   # no cmp: diffutils is missing on some minimal images
