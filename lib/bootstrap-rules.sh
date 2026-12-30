#!/usr/bin/env bash
# agent-stack bootstrap part: the kit folder with the rule files (decision 65). Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2154  # shared variables live in bootstrap.sh and the other parts

# The rule texts are written for any AI. This part puts them where Claude Code reads them, with its tool map, and links the
# folder to the neutral path the texts name (~/.agents/agent-stack), so another AI tool on the server can read the same files.
KIT_LINK="$HOME/.agents/agent-stack"
install_rules() {
  local d="$CLAUDE_DIR/agent-stack"
  mkdir -p "$d"
  install_core_rules "$CLAUDE_DIR/CLAUDE.md" "$HERE/03-AGENTS.md"
  install -m 644 "$HERE/03-AGENTS.md" "$d/CORE.md"     # the same core for a tool that does not load CLAUDE.md
  install -m 644 "$HERE/03b-MAIN.md" "$d/MAIN.md"      # main session, by the SessionStart hook
  install -m 644 "$HERE/03c-ICM.md" "$d/ICM.md"        # read on demand (MAIN-2.8)
  install -m 644 "$HERE/03d-DETAIL.md" "$d/DETAIL.md"  # read on demand (DETAIL-n pointers)
  install -m 644 "$HERE/03e-AUTO.md" "$d/AUTO.md"      # read on demand (DETAIL-2.11, auto build)
  install -m 644 "$HERE/tools/claude-code/TOOLS.md" "$d/TOOLS.md"
  # links to what lives elsewhere in the Claude folder; a real file or folder of yours with that name stays
  rules_link ../output-styles/agent-stack.md "$d/REPLY.md"
  rules_link ../skills "$d/skills"
  rules_link ../agents "$d/agents"
  mkdir -p "${KIT_LINK%/*}"; rules_link "$d" "$KIT_LINK"
  log "wrote $CLAUDE_DIR/CLAUDE.md (core, all agents) and the rule files in $d (also at $KIT_LINK)"
}
rules_link() { # rules_link <target> <link>
  if [ -e "$2" ] && [ ! -L "$2" ]; then warn "$2 is yours: not replaced by a link to $1"; return 0; fi
  ln -sfn "$1" "$2"
}
verify_rules() { # uses ok, bad and chk of verify()
  local n
  chk "global CLAUDE.md v3 core" grep -q "agent-stack core v3" "$CLAUDE_DIR/CLAUDE.md"
  for n in CORE MAIN ICM DETAIL AUTO TOOLS; do chk "$n.md installed" test -s "$CLAUDE_DIR/agent-stack/$n.md"; done
  for n in REPLY.md MAIN.md skills/lesson/SKILL.md agents/lean-worker.md; do chk "rule files at ~/.agents/agent-stack: $n" test -s "$KIT_LINK/$n"; done
}
