#!/usr/bin/env bash
# agent-stack bootstrap part: Claude Code plugins and copied skills. Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

# ---------- Claude Code plugins ----------
market_ref() { # market_ref <marketplace>: the ref it was added with ("" = default branch, "?" = unknown)
  local f="$CLAUDE_DIR/plugins/known_marketplaces.json"
  [ -f "$f" ] || { echo "?"; return 0; }
  jq -r --arg m "$1" 'if has($m) then (.[$m].source.ref // "") else "?" end' "$f" 2>/dev/null || echo "?"
}

add_plugin() { # add_plugin <marketplace-source> <marketplace-name> <plugin>
  local src="$1" market="$2" plugin="$3" want="" have_ref
  local markets plugins
  case "$src" in *#*) want="${src#*#}" ;; esac
  markets="$(claude plugin marketplace list 2>/dev/null || true)"
  if grep -qw -- "$market" <<<"$markets"; then
    # a pin change needs a fresh marketplace; removing it also uninstalls its plugins (reinstalled below)
    have_ref="$(market_ref "$market")"
    if [ "$have_ref" != "?" ] && [ "$have_ref" != "$want" ]; then
      log "marketplace $market: pin ${have_ref:-default branch} -> ${want:-default branch}, re-adding it (plugin data and options kept)"
      repin_keep "$market"
      claude plugin marketplace remove "$market" >/dev/null
      markets=""
    fi
  fi
  if ! grep -qw -- "$market" <<<"$markets"; then
    log "adding marketplace $src"
    claude plugin marketplace add "$src"
  fi
  plugins="$(claude plugin list 2>/dev/null || true)"
  if grep -q -- "${plugin}@${market}" <<<"$plugins"; then
    log "plugin ${plugin}@${market} already installed"
  else
    log "installing ${plugin}@${market}"
    claude plugin install "${plugin}@${market}"
    repin_restore "$market"
  fi
}

# A marketplace removal deletes its plugins' data (~/.claude/plugins/data/<id>) and options (settings.json
# pluginConfigs). Before a re-pin: save the options, uninstall with --keep-data. After install: restore options.
# Sensitive options live in the OS credential store and may need to be entered again.
repin_keep() { # repin_keep <marketplace>
  local m="$1" s="$CLAUDE_DIR/settings.json" p
  mkdir -p "$BACKUP_DIR"
  if [ -f "$s" ]; then
    jq --arg m "@$m" '(.pluginConfigs // {}) | with_entries(select(.key | endswith($m)))' "$s" > "$BACKUP_DIR/pluginConfigs-$m.json"
  fi
  for p in $(claude plugin list 2>/dev/null | grep -oE "[A-Za-z0-9._-]+@$m" | sort -u); do
    claude plugin uninstall --keep-data "$p" >/dev/null 2>&1 || warn "could not uninstall $p with --keep-data"
  done
}

repin_restore() { # repin_restore <marketplace>: put saved options back where the settings have none
  local m="$1" s="$CLAUDE_DIR/settings.json" saved="$BACKUP_DIR/pluginConfigs-$1.json"
  [ -s "$saved" ] && [ -f "$s" ] || return 0
  [ "$(jq 'length' "$saved")" -gt 0 ] || return 0
  jq --slurpfile k "$saved" '.pluginConfigs = ($k[0] + (.pluginConfigs // {}))' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
}

install_plugins() {
  local list; list="$(claude plugin list 2>/dev/null || true)"
  grep -q "ecc@" <<<"$list" && die "ECC plugin is installed. Remove it first: claude plugin uninstall ecc@ecc"
  grep -q "mattpocock-skills@" <<<"$list" && die "mattpocock-skills plugin is installed. Remove it first: it duplicates superpowers skills."
  grep -q "superpowers@claude-plugins-official" <<<"$list" && die "superpowers@claude-plugins-official is installed. Remove it first: it would load twice."
  grep -qE "(static-analysis|gh-cli|semgrep-rule-creator)@trailofbits" <<<"$list" && \
    die "Trail of Bits static-analysis / gh-cli / semgrep-rule-creator overlap with this stack (see 06-components.md). Uninstall them."
  # decision 56: graphify is the CLI, a copied skill and 3 hooks in settings.json. Its plugin also started an MCP
  # server in every session (tools denied since decision 24), so the plugin and its marketplace go.
  if grep -q "graphify@graphify" <<<"$list"; then
    log "removing the graphify plugin (decision 56): its CLI, skill and hooks stay"
    claude plugin uninstall graphify@graphify >/dev/null 2>&1 || warn "could not uninstall graphify@graphify"
  fi
  if grep -qw -- graphify <<<"$(claude plugin marketplace list 2>/dev/null || true)"; then
    claude plugin marketplace remove graphify >/dev/null 2>&1 || warn "could not remove the graphify marketplace"
  fi
  add_plugin "obra/superpowers#${SUPERPOWERS_REF}"          superpowers-dev superpowers
  add_plugin "DietrichGebert/ponytail#${PONYTAIL_REF}"       ponytail        ponytail
  add_plugin "ayghri/i-have-adhd#${ADHD_REF}"                i-have-adhd     i-have-adhd
  add_plugin "cathrynlavery/diagram-design${DIAGRAM_REF:+#$DIAGRAM_REF}" diagram-design diagram-design
  if [ "$WITH_TOB" = "1" ]; then
    for p in differential-review insecure-defaults supply-chain-risk-auditor; do
      add_plugin "trailofbits/skills${TOB_REF:+#$TOB_REF}" trailofbits "$p"
    done
  fi
}

# ---------- hand-picked skills (copied, not plugins) ----------
fetch_src() { # fetch_src <owner/repo> <ref> <dir>
  rm -rf "${SRC_DIR:?}/${3:?}"
  # git 2.52 warns "refs/tags/X is not a commit!" for annotated tags (harmless): drop it, keep git's status
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$2" "https://github.com/$1" "$SRC_DIR/$3" 2>&1 |
    { grep -Ev '^warning: refs/tags/[^ ]+ [0-9a-f]+ is not a commit!$' >&2 || :; }
  return "${PIPESTATUS[0]}"
}

fetch_src_sha() { # fetch_src_sha <owner/repo> <commit-sha> <dir>: for repos with no tags
  rm -rf "${SRC_DIR:?}/${3:?}"
  git init -q "$SRC_DIR/$3"
  git -C "$SRC_DIR/$3" fetch -q --depth 1 "https://github.com/$1" "$2"
  git -c advice.detachedHead=false -C "$SRC_DIR/$3" checkout -q FETCH_HEAD
  [ "$(git -C "$SRC_DIR/$3" rev-parse HEAD)" = "$2" ] || die "$1: fetched commit is not $2"
}

copy_skill() { # copy_skill <src-skill-dir> <origin-label>
  local src="$1" name dest
  name="$(basename "$src")"
  dest="$CLAUDE_DIR/skills/$name"
  [ -f "$src/SKILL.md" ] || die "skill not found: $src"
  if [ -d "$dest" ] && [ ! -f "$dest/.agent-stack" ]; then
    mkdir -p "$BACKUP_DIR/skills"
    mv "$dest" "$BACKUP_DIR/skills/"
    warn "moved user-owned skill $name to $BACKUP_DIR/skills/"
  fi
  rm -rf "$dest"
  mkdir -p "$CLAUDE_DIR/skills"
  cp -a "$src" "$dest"
  printf '%s\n' "$2" > "$dest/.agent-stack"
  log "skill $name <- $2"
}

# Kit agents: one file each in ~/.claude/agents, marked as a kit file; an owner file of the same name is backed up.
install_agents() {
  local f dest
  mkdir -p "$CLAUDE_DIR/agents"
  for f in "$HERE"/agents/*.md; do
    dest="$CLAUDE_DIR/agents/$(basename "$f")"
    if [ -f "$dest" ] && ! grep -q '<!-- agent-stack: kit file' "$dest"; then
      mkdir -p "$BACKUP_DIR/agents"; mv "$dest" "$BACKUP_DIR/agents/"
      warn "moved user-owned agent $(basename "$f") to $BACKUP_DIR/agents/"
    fi
    install -m 644 "$f" "$dest"
    # the neutral text, then the steps only this AI tool needs (tools/claude-code/<agent>.md)
    [ ! -f "$HERE/tools/claude-code/${f##*/}" ] || cat "$HERE/tools/claude-code/${f##*/}" >> "$dest"
    log "agent $(basename "$f" .md) <- agent-stack"
  done
}

install_skills() {
  mkdir -p "$SRC_DIR"
  fetch_src mattpocock/skills "$MATTPOCOCK_REF" mattpocock
  local mp="$SRC_DIR/mattpocock/skills"
  copy_skill "$mp/productivity/grilling"         "mattpocock/skills@$MATTPOCOCK_REF"
  copy_skill "$mp/engineering/domain-modeling"   "mattpocock/skills@$MATTPOCOCK_REF"
  copy_skill "$mp/engineering/grill-with-docs"   "mattpocock/skills@$MATTPOCOCK_REF"
  if [ "$WITH_RETRO" = "1" ]; then
    copy_skill "$mp/engineering/retro"               "mattpocock/skills@$MATTPOCOCK_REF"
    copy_skill "$mp/productivity/writing-for-agents" "mattpocock/skills@$MATTPOCOCK_REF"
  fi
  copy_skill "$HERE/skills/lesson"                 "agent-stack"
  copy_skill "$HERE/skills/token-cost"             "agent-stack"
  fetch_src Graphify-Labs/graphify "$GRAPHIFY_REF" graphify   # /graphify (first build, docs): same files the plugin had
  copy_skill "$SRC_DIR/graphify/skills/graphify" "Graphify-Labs/graphify@$GRAPHIFY_REF"
  fetch_src affaan-m/ECC "$ECC_REF" ecc
  copy_skill "$SRC_DIR/ecc/skills/deployment-patterns" "affaan-m/ECC@$ECC_REF"
  copy_skill "$SRC_DIR/ecc/skills/canary-watch"        "affaan-m/ECC@$ECC_REF"
  if [ "$WITH_ICM" = "1" ]; then
    fetch_src_sha RinDig/icm-architect "$ICM_REF" icm-architect
    copy_skill "$SRC_DIR/icm-architect" "RinDig/icm-architect@${ICM_REF:0:12}"
    rm -rf "$CLAUDE_DIR/skills/icm-architect/.git"
  fi
}
