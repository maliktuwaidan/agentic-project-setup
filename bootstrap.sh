#!/usr/bin/env bash
# shellcheck disable=SC2034  # *_SHA_<arch> vars are read through indirect expansion ${!name}
# agent-stack v4 bootstrap: Claude Code + superpowers, ponytail, RTK OSS, graphify,
# diagram-design, mattpocock grilling, ECC deploy skills, i-have-adhd, icm-architect,
# Trail of Bits security skills, server security tools, permission guards,
# Bash sandbox (auto-allow), secrets (fnox + agent-secrets), git/gh without prompts,
# and agent-project-init (per-project, only the components a repo needs).
#
# Usage (install.sh clones or updates the kit, then runs this):
#   ./bootstrap.sh                    install or update (idempotent)
#   ./bootstrap.sh --install-prereqs  also apt-install git, curl, jq, gh, Node 22, uv, Claude Code,
#                                     bubblewrap, socat, age (+ AppArmor profile for bwrap when needed)
#   ./bootstrap.sh --no-push-key      skip the kit deploy key (server never sends stack lessons)
#   ./bootstrap.sh --verify           run the checks only
#
# GitHub access step: gh login (GH_TOKEN, or device code when a terminal is open), then
# 'agent-lessons push-key' (adds the key itself when gh is repo admin). Never blocks without a terminal.
#
# Options (env):
#   WITH_RETRO=0       skip /retro + writing-for-agents
#   ADHD_MODE=full     inject the full i-have-adhd skill every session (~1900 tok);
#                      default 'compact' keeps its rules inside MAIN.md (~250 tok)
#   WITH_TOB=0         skip Trail of Bits security plugins
#   WITH_ICM=0         skip the icm-architect skill (ICM workspaces)
set -euo pipefail

# ---------- pinned versions (reviewed 2026-12-05) ----------
SUPERPOWERS_REF="v7.0.2"
PONYTAIL_REF="v5.3.3"
GRAPHIFY_REF="v0.9.126"
GRAPHIFY_PY="0.9.126"
ADHD_REF="v0.4.1"
DIAGRAM_REF=""            # no tags upstream; installs main at run time
TOB_REF=""                # no tags upstream; installs main at run time
MATTPOCOCK_REF="v1.3.2"
ECC_REF="v2.2.3"
RTK_REF="v1.3.0"
ICM_REF="8bc2f5610d3843b3ffa31a142effe6b6337fef3c"  # RinDig/icm-architect: no tags upstream, pinned by commit SHA
ZIZMOR_PY="1.33.1"

# security tools: version + sha256 per arch (x86_64 | aarch64), checked against upstream checksum files
GITLEAKS_V="8.30.1"
GITLEAKS_SHA_x86_64="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
GITLEAKS_SHA_aarch64="e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080"
OSV_V="2.7.1"
OSV_SHA_x86_64="fb7dab19a8bd9bbe5c3189f09d4b7ee1820c9553a23bac202648a56efd2f6ee8"
OSV_SHA_aarch64="983d22fbad9724514e3fcc6acc83b5fa64c5ffa6b0d9f510028f22c1b223ff81"
OPENGREP_V="1.33.1"       # v2.x tags exist upstream but have no release binaries yet
OPENGREP_SHA_x86_64="46e8133cc490f9f50518061590ce2f6be5a08afaeda034471c0ceda4b3899808"
OPENGREP_SHA_aarch64="d1433f63a90b8bc0b6ad4b498a13b372b856ce9a754a43484ba4920fe2d76dcf"
LEFTHOOK_V="2.3.1"
LEFTHOOK_SHA_x86_64="985c0bfedb3f9b255dae7fa89fdccadd1983c7bf90a9f0f878bf43e235e3ea31"
LEFTHOOK_SHA_aarch64="7a2d75e0f4a610f4ded7059cd7cfbd1009844906477798eee935f98ee6bc7bdb"
FNOX_V="1.51.0"           # no upstream checksum file: sha256 taken from the release assets on 2026-12-05
FNOX_SHA_x86_64="4189a764686b6b0d1fef7c5001edb52f3f797fb66e7c64b2a8a2e6d1832e3fc9"
FNOX_SHA_aarch64="b3146b9a6fa997e7a009452e28bc3a40e1bfd5cf292a6a4887095f31037ef603"
CLAUDE_MIN="2.1.285"      # sandbox: user allowUnsandboxedCommands=false holds against a project's true

WITH_RETRO="${WITH_RETRO:-1}"
ADHD_MODE="${ADHD_MODE:-compact}"
WITH_TOB="${WITH_TOB:-1}"
WITH_ICM="${WITH_ICM:-1}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
BIN_DIR="$HOME/.local/bin"
SRC_DIR="$HOME/.local/share/agent-stack/src"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="$CLAUDE_DIR/backup-agent-stack-$STAMP"
ARCH="$(uname -m)"; [ "$ARCH" = "arm64" ] && ARCH="aarch64"
export PATH="$BIN_DIR:$PATH"

log()  { printf '\033[1;34m[agent-stack]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

backup() { # backup <path>
  [ -e "$1" ] || return 0
  mkdir -p "$BACKUP_DIR"
  cp -a "$1" "$BACKUP_DIR/"
  log "backed up $1 -> $BACKUP_DIR/"
}

# ---------- prerequisites ----------
version_ge() { # version_ge <have> <want>: true when have >= want (dotted numbers)
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
}

bwrap_works() { bwrap --ro-bind / / --dev /dev --unshare-net true >/dev/null 2>&1; }

# Ubuntu 23.10+ blocks unprivileged user namespaces for unknown programs; the Claude Code
# sandboxing docs give this AppArmor profile for /usr/bin/bwrap.
setup_bwrap_apparmor() {
  bwrap_works && return 0
  [ "$(sysctl -n kernel.apparmor_restrict_unprivileged_userns 2>/dev/null || echo 0)" = "1" ] || return 0
  [ -x /usr/bin/bwrap ] && [ ! -e /etc/apparmor.d/bwrap ] || return 0
  log "AppArmor: adding the bwrap profile (Claude Code sandbox docs)"
  sudo tee /etc/apparmor.d/bwrap >/dev/null <<'EOF'
abi <abi/4.0>,
include <tunables/global>

profile bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
  include if exists <local/bwrap>
}
EOF
  sudo systemctl reload apparmor || warn "apparmor reload failed: reboot or run 'sudo systemctl reload apparmor'"
}

install_prereqs() {
  have apt-get || die "--install-prereqs supports Debian/Ubuntu only. Install manually (see 01-prereqs.md)."
  sudo apt-get update -y
  sudo apt-get install -y git curl jq ca-certificates gnupg openssh-client bubblewrap socat age
  setup_bwrap_apparmor
  if ! have gh; then
    sudo mkdir -p -m 755 /etc/apt/keyrings
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
    sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
    sudo apt-get update -y && sudo apt-get install -y gh
  fi
  if ! have node || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
    curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
    sudo apt-get install -y nodejs
  fi
  have uv || curl -LsSf https://astral.sh/uv/install.sh | sh
  have claude || curl -fsSL https://claude.ai/install.sh | bash -s stable
}

check_prereqs() {
  local missing=()
  for c in git curl jq node uv claude sha256sum python3 bwrap socat age-keygen; do have "$c" || missing+=("$c"); done
  [ ${#missing[@]} -eq 0 ] || die "missing: ${missing[*]}. Run with --install-prereqs or see 01-prereqs.md (bwrap = bubblewrap, age-keygen = age)."
  [ "$(node -p 'process.versions.node.split(".")[0]')" -ge 20 ] || die "Node 20+ required."
  case "$ARCH" in x86_64|aarch64) ;; *) die "unsupported CPU: $ARCH (x86_64 or aarch64 only)";; esac
  local cv; cv="$(claude --version 2>/dev/null | awk '{print $1}')"
  version_ge "${cv:-0}" "$CLAUDE_MIN" || die "Claude Code $CLAUDE_MIN+ required for the sandbox settings (have ${cv:-none}): claude update"
  bwrap_works || die "bubblewrap cannot create a sandbox (AppArmor?). Run with --install-prereqs or see 01-prereqs.md."
  [ "$(id -u)" -ne 0 ] || warn "running as root: Claude Code config goes to /root/.claude"
  have gh || warn "gh not installed: superpowers cannot open PRs (see 01-prereqs.md)"
  git config --global user.email >/dev/null || warn "git user.email not set: commits will fail"
}

# ---------- downloads with pinned sha256 ----------
fetch_verified() { # fetch_verified <url> <sha256> <out>
  local tmp; tmp="$(mktemp)"
  curl -fsSL -o "$tmp" "$1"
  echo "$2  $tmp" | sha256sum -c - >/dev/null || { rm -f "$tmp"; die "sha256 mismatch for $1"; }
  mv "$tmp" "$3"
}

tool_is() { # tool_is <bin> <version> [version-flag]
  # capture first: "cmd | grep -q" under pipefail fails at random when grep exits early (SIGPIPE)
  local out
  have "$1" || return 1
  out="$("$1" "${3:-version}" 2>&1)" || true
  grep -q -- "$2" <<<"$out"
}

install_security_tools() {
  mkdir -p "$BIN_DIR"
  local sha a
  if tool_is gitleaks "$GITLEAKS_V"; then log "gitleaks $GITLEAKS_V present"; else
    a=x64; [ "$ARCH" = aarch64 ] && a=arm64
    sha="GITLEAKS_SHA_$ARCH"
    fetch_verified "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_V/gitleaks_${GITLEAKS_V}_linux_$a.tar.gz" "${!sha}" /tmp/gitleaks.tgz
    tar -xzf /tmp/gitleaks.tgz -C "$BIN_DIR" gitleaks && rm -f /tmp/gitleaks.tgz
    log "gitleaks $GITLEAKS_V installed"
  fi
  if tool_is osv-scanner "$OSV_V" --version; then log "osv-scanner $OSV_V present"; else
    a=amd64; [ "$ARCH" = aarch64 ] && a=arm64
    sha="OSV_SHA_$ARCH"
    fetch_verified "https://github.com/google/osv-scanner/releases/download/v$OSV_V/osv-scanner_linux_$a" "${!sha}" "$BIN_DIR/osv-scanner"
    chmod +x "$BIN_DIR/osv-scanner"; log "osv-scanner $OSV_V installed"
  fi
  if tool_is opengrep "$OPENGREP_V" --version; then log "opengrep $OPENGREP_V present"; else
    a=x86; [ "$ARCH" = aarch64 ] && a=aarch64
    sha="OPENGREP_SHA_$ARCH"
    fetch_verified "https://github.com/opengrep/opengrep/releases/download/v$OPENGREP_V/opengrep_manylinux_$a" "${!sha}" "$BIN_DIR/opengrep"
    chmod +x "$BIN_DIR/opengrep"; log "opengrep $OPENGREP_V installed"
  fi
  if tool_is lefthook "$LEFTHOOK_V"; then log "lefthook $LEFTHOOK_V present"; else
    a=x86_64; [ "$ARCH" = aarch64 ] && a=arm64
    sha="LEFTHOOK_SHA_$ARCH"
    fetch_verified "https://github.com/evilmartians/lefthook/releases/download/v$LEFTHOOK_V/lefthook_${LEFTHOOK_V}_Linux_$a.gz" "${!sha}" /tmp/lefthook.gz
    gunzip -c /tmp/lefthook.gz > "$BIN_DIR/lefthook" && rm -f /tmp/lefthook.gz
    chmod +x "$BIN_DIR/lefthook"; log "lefthook $LEFTHOOK_V installed"
  fi
  if tool_is fnox "$FNOX_V" --version; then log "fnox $FNOX_V present"; else
    sha="FNOX_SHA_$ARCH"
    fetch_verified "https://github.com/jdx/fnox/releases/download/v$FNOX_V/fnox-$ARCH-unknown-linux-gnu.tar.gz" "${!sha}" /tmp/fnox.tgz
    tar -xzf /tmp/fnox.tgz -C "$BIN_DIR" fnox && rm -f /tmp/fnox.tgz
    chmod +x "$BIN_DIR/fnox"; log "fnox $FNOX_V installed"
  fi
  log "installing zizmor $ZIZMOR_PY"
  uv tool install --force "zizmor==${ZIZMOR_PY}" >/dev/null
}

# ---------- RTK (Apache-2.0 OSS edition) ----------
install_rtk() {
  if tool_is rtk "${RTK_REF#v}" --version; then
    log "rtk ${RTK_REF} already installed"
  else
    log "installing rtk ${RTK_REF} (oss edition)"
    curl -fsSL "https://raw.githubusercontent.com/rtk-ai/rtk/refs/tags/${RTK_REF}/install.sh" \
      | RTK_EDITION=oss RTK_VERSION="$RTK_REF" sh
  fi
  rtk gain >/dev/null 2>&1 || die "wrong 'rtk' on PATH (crates.io Rust Type Kit?). 'rtk gain' must work."
}

# ---------- graphify CLI ----------
install_graphify_cli() {
  log "installing graphify CLI ${GRAPHIFY_PY}"
  uv tool install --force "graphifyy==${GRAPHIFY_PY}" >/dev/null
}

# ---------- Claude Code plugins ----------
add_plugin() { # add_plugin <marketplace-source> <marketplace-name> <plugin>
  local src="$1" market="$2" plugin="$3"
  local markets plugins
  markets="$(claude plugin marketplace list 2>/dev/null || true)"
  plugins="$(claude plugin list 2>/dev/null || true)"
  if ! grep -qw -- "$market" <<<"$markets"; then
    log "adding marketplace $src"
    claude plugin marketplace add "$src"
  fi
  if grep -q -- "${plugin}@${market}" <<<"$plugins"; then
    log "plugin ${plugin}@${market} already installed"
  else
    log "installing ${plugin}@${market}"
    claude plugin install "${plugin}@${market}"
  fi
}

install_plugins() {
  local list; list="$(claude plugin list 2>/dev/null || true)"
  grep -q "ecc@" <<<"$list" && die "ECC plugin is installed. Remove it first: claude plugin uninstall ecc@ecc"
  grep -q "mattpocock-skills@" <<<"$list" && die "mattpocock-skills plugin is installed. Remove it first: it duplicates superpowers skills."
  grep -q "superpowers@claude-plugins-official" <<<"$list" && die "superpowers@claude-plugins-official is installed. Remove it first: it would load twice."
  grep -qE "(static-analysis|gh-cli|semgrep-rule-creator)@trailofbits" <<<"$list" && \
    die "Trail of Bits static-analysis / gh-cli / semgrep-rule-creator overlap with this stack (see 06-components.md). Uninstall them."
  add_plugin "obra/superpowers#${SUPERPOWERS_REF}"          superpowers-dev superpowers
  add_plugin "DietrichGebert/ponytail#${PONYTAIL_REF}"       ponytail        ponytail
  add_plugin "Graphify-Labs/graphify#${GRAPHIFY_REF}"        graphify        graphify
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
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$2" "https://github.com/$1" "$SRC_DIR/$3"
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
  fetch_src affaan-m/ECC "$ECC_REF" ecc
  copy_skill "$SRC_DIR/ecc/skills/deployment-patterns" "affaan-m/ECC@$ECC_REF"
  copy_skill "$SRC_DIR/ecc/skills/canary-watch"        "affaan-m/ECC@$ECC_REF"
  if [ "$WITH_ICM" = "1" ]; then
    fetch_src_sha RinDig/icm-architect "$ICM_REF" icm-architect
    copy_skill "$SRC_DIR/icm-architect" "RinDig/icm-architect@${ICM_REF:0:12}"
    rm -rf "$CLAUDE_DIR/skills/icm-architect/.git"
  fi
}

# ---------- permission guards (replace the ECC guard hooks) ----------
PERM_DENY='[
  "Bash(*--no-verify*)",
  "Bash(*LEFTHOOK=0*)",
  "Bash(git push *--force*)",
  "Bash(git push -f *)",
  "Bash(git push * -f)",
  "Bash(git push * -f *)",
  "Read(**/.env)",
  "Read(**/.env.*)",
  "Read(!**/.env.example)",
  "Edit(**/.env)",
  "Edit(**/.env.*)",
  "Edit(!**/.env.example)",
  "Read(**/*.pem)",
  "Read(**/*.key)",
  "Read(~/.ssh/**)",
  "Read(~/.config/gh/**)",
  "Read(~/.config/fnox/**)",
  "Read(~/.config/agent-stack/secrets/**)",
  "Read(~/.claude/.credentials.json)",
  "Edit(~/.ssh/**)",
  "Edit(~/.config/gh/**)",
  "Edit(~/.config/fnox/**)",
  "Edit(~/.config/agent-stack/**)",
  "Edit(~/.claude/settings.json)",
  "Edit(~/.local/bin/**)",
  "Edit(~/.gitconfig)",
  "Edit(~/.config/git/**)",
  "Edit(**/.git/hooks/**)",
  "Edit(**/.git/config)",
  "Edit(**/.claude/settings.json)",
  "Edit(**/.claude/settings.local.json)",
  "Edit(**/.mcp.json)",
  "Bash(fnox)",
  "Bash(fnox *)",
  "Bash(*agent-secrets init*)",
  "Bash(*agent-secrets set *)",
  "Bash(*agent-secrets rm *)",
  "Bash(*agent-secrets remove *)",
  "Bash(*agent-secrets allow *)",
  "Bash(*agent-secrets revoke *)",
  "Bash(*git config *)",
  "Bash(*git -c *)",
  "Bash(*gh auth token*)",
  "Bash(*--show-token*)"
]'
# git and gh run with no prompt. Local git runs in the sandbox (auto-allow); network git and gh
# run outside it (excludedCommands) and need these allow rules. agent-guard checks them first.
PERM_ALLOW='[
  "Bash(git *)",
  "Bash(gh *)",
  "Bash(agent-secrets run *)",
  "Bash(agent-secrets list*)",
  "Bash(agent-secrets ls*)",
  "Bash(agent-secrets doctor*)",
  "Bash(agent-secrets ci-check*)",
  "Bash(agent-lessons status*)",
  "Bash(agent-lessons stack-sync*)",
  "Bash(agent-lessons check-push*)"
]'
PERM_ASK='[
  "Bash(rm -rf /*)",
  "Bash(rm -rf ~*)",
  "Bash(gh release *)",
  "Bash(gh repo delete *)"
]'
# v4 asks that git auto-allow replaced: removed from settings.json on update
PERM_ASK_RETIRED='[
  "Bash(git reset --hard*)",
  "Bash(git clean -f*)",
  "Bash(git push * main)",
  "Bash(git push * master)"
]'

# ---------- Bash sandbox (user settings: a repo cannot widen these) ----------
# Auto-allow: sandboxed commands run with no prompt. Strict: no unsandboxed retry.
# Outside the sandbox only: git network commands (SSH deploy key, gh credential helper), gh (its
# token file is denied inside), agent-secrets (needs the age key), agent-lessons (kit clone).
# Credentials: env vars unset before each sandboxed command; files via the Read deny rules above.
SANDBOX_ADD='{
  "enabled": true,
  "failIfUnavailable": true,
  "autoAllowBashIfSandboxed": true,
  "allowUnsandboxedCommands": false,
  "excludedCommands": [
    "git push *", "git fetch *", "git pull *", "git clone *", "git ls-remote *",
    "rtk git push *", "rtk git fetch *", "rtk git pull *", "rtk git clone *", "rtk git ls-remote *",
    "gh *", "rtk gh *",
    "agent-secrets *", "agent-lessons *"
  ],
  "filesystem": {
    "allowWrite": ["~/.npm", "~/.cache", "~/.local/share/rtk"]
  },
  "network": {
    "allowedDomains": [
      "github.com", "*.github.com", "*.githubusercontent.com",
      "registry.npmjs.org", "pypi.org", "files.pythonhosted.org",
      "crates.io", "*.crates.io", "proxy.golang.org", "sum.golang.org"
    ]
  },
  "credentials": {
    "envVars": [
      {"name": "GH_TOKEN", "mode": "deny"},
      {"name": "GITHUB_TOKEN", "mode": "deny"},
      {"name": "FORGEJO_TOKEN", "mode": "deny"},
      {"name": "ANTHROPIC_API_KEY", "mode": "deny"},
      {"name": "FNOX_AGE_KEY", "mode": "deny"},
      {"name": "OP_SERVICE_ACCOUNT_TOKEN", "mode": "deny"}
    ]
  }
}'
GUARD_HOOK_CMD="$BIN_DIR/agent-guard"

# ---------- token settings ----------
# PONYTAIL_MAP=0: graphify is the code map, ponytail's own map would add ~600 tok per session.
# PONYTAIL_SUBAGENT_MATCHER: no ponytail rules (~830 tok) for read-only subagents.
# GRAPHIFY_HOOK_NUDGE_CAP=1: the rules already say "graphify first"; one reminder per agent is enough.
ENV_ADD='{
  "PONYTAIL_QUIET_STARTUP": "1",
  "PONYTAIL_MAP": "0",
  "PONYTAIL_SUBAGENT_MATCHER": "^(?!(explore|plan|statusline-setup|claude-code-guide)$)",
  "GRAPHIFY_HOOK_NUDGE_CAP": "1",
  "RTK_TELEMETRY_DISABLED": "1"
}'
MAIN_HOOK_CMD='cat "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/agent-stack/MAIN.md"'

# ---------- settings merge (keeps the user's own entries) ----------
merge_settings() { # merge_settings <settings.json>
  local s="$1"
  [ -f "$s" ] || echo '{}' > "$s"
  backup "$s"
  jq --argjson deny "$PERM_DENY" --argjson ask "$PERM_ASK" --argjson allow "$PERM_ALLOW" \
     --argjson retired "$PERM_ASK_RETIRED" --argjson sb "$SANDBOX_ADD" \
     --arg main "$MAIN_HOOK_CMD" --arg guard "$GUARD_HOOK_CMD" --argjson ENV_ADD "$ENV_ADD" '
    def ounion($a; $b): reduce $b[] as $x ($a; if index([$x]) then . else . + [$x] end);
    def nounion($a; $b): reduce $b[] as $x ($a; if any(.[]; .name == $x.name) then . else . + [$x] end);
    def nohook($h; $needle): ($h // []) | map(select((.hooks // []) | map(.command // "") | any(contains($needle)) | not));
    .env = ((.env // {}) + $ENV_ADD)
    | .hooks = (.hooks // {})
    | .hooks.SessionStart = (nohook(.hooks.SessionStart; "agent-stack/MAIN.md")
        + [{"matcher":"startup|clear|compact","hooks":[{"type":"command","command":$main}]}])
    | .hooks.PreToolUse = ([{"matcher":"Bash","hooks":[{"type":"command","command":$guard}]}]
        + nohook(.hooks.PreToolUse; "agent-guard"))
    | .permissions = (.permissions // {})
    | .permissions.deny  = ounion(.permissions.deny  // []; $deny)
    | .permissions.allow = ounion(.permissions.allow // []; $allow)
    | .permissions.ask   = ounion((.permissions.ask // []) - $retired; $ask)
    | .sandbox = (.sandbox // {})
    | .sandbox.enabled = $sb.enabled
    | .sandbox.failIfUnavailable = $sb.failIfUnavailable
    | .sandbox.autoAllowBashIfSandboxed = $sb.autoAllowBashIfSandboxed
    | .sandbox.allowUnsandboxedCommands = $sb.allowUnsandboxedCommands
    | .sandbox.excludedCommands = ounion(.sandbox.excludedCommands // []; $sb.excludedCommands)
    | .sandbox.filesystem.allowWrite = ounion(.sandbox.filesystem.allowWrite // []; $sb.filesystem.allowWrite)
    | .sandbox.network.allowedDomains = ounion(.sandbox.network.allowedDomains // []; $sb.network.allowedDomains)
    | .sandbox.credentials.envVars = nounion(.sandbox.credentials.envVars // []; $sb.credentials.envVars)
  ' "$s" > "$s.tmp"
  mv "$s.tmp" "$s"
}

# ---------- config ----------
install_config() {
  mkdir -p "$CLAUDE_DIR"
  if [ -f "$CLAUDE_DIR/CLAUDE.md" ] && ! cmp -s "$HERE/03-CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"; then
    backup "$CLAUDE_DIR/CLAUDE.md"
  fi
  cp "$HERE/03-CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"
  mkdir -p "$CLAUDE_DIR/agent-stack"
  cp "$HERE/03b-MAIN.md" "$CLAUDE_DIR/agent-stack/MAIN.md"
  log "wrote $CLAUDE_DIR/CLAUDE.md (core, all agents) and agent-stack/MAIN.md (main session only)"

  # RTK hook + RTK.md (CLAUDE.md already carries @RTK.md)
  RTK_TELEMETRY_DISABLED=1 rtk init -g --auto-patch </dev/null

  # secrets store, guard hook, wrapper (before settings: the sandbox denies need the folders to exist)
  install -m 755 "$HERE/secrets.sh" "$BIN_DIR/agent-secrets"
  install -m 755 "$HERE/guard.sh" "$BIN_DIR/agent-guard"
  "$BIN_DIR/agent-secrets" init
  mkdir -p "$HOME/.ssh" "$HOME/.config/gh" && chmod 700 "$HOME/.ssh"

  # settings.json: env, hooks, permission guards, sandbox. Ordered union keeps "!" carve-outs after their rules.
  merge_settings "$CLAUDE_DIR/settings.json"
  log "merged env, hooks, permission guards and sandbox into $CLAUDE_DIR/settings.json"

  # ponytail default level
  local p="$HOME/.config/ponytail/config.json"
  mkdir -p "$(dirname "$p")"
  [ -f "$p" ] || echo '{}' > "$p"
  jq '.defaultMode = "full"' "$p" > "$p.tmp" && mv "$p.tmp" "$p"

  # i-have-adhd: compact rules in MAIN.md (default) or the full skill every session
  if [ "$ADHD_MODE" = "full" ]; then touch "$CLAUDE_DIR/.i-have-adhd-always"
  else rm -f "$CLAUDE_DIR/.i-have-adhd-always"; fi

  # token audit + lessons helper; stack lessons inbox; where the kit repo lives (for stack-sync)
  install -m 755 "$HERE/token-audit.py" "$BIN_DIR/agent-token-audit"
  install -m 755 "$HERE/lessons.sh" "$BIN_DIR/agent-lessons"
  [ -f "$CLAUDE_DIR/agent-stack/lessons-inbox.md" ] || \
    printf '# Stack lessons inbox\n\nStack lessons from this server. Format: /lesson skill. Send with: agent-lessons stack-sync\n\n<!-- entries below -->\n' \
    > "$CLAUDE_DIR/agent-stack/lessons-inbox.md"
  if git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1; then printf '%s\n' "$HERE" > "$CLAUDE_DIR/agent-stack/kit-path"
  else warn "kit folder is not a git clone: 'agent-lessons stack-sync' will need --repo <clone>"; fi

  # project template + per-project initializer
  rm -rf "$CLAUDE_DIR/templates/product-brand-project"
  mkdir -p "$CLAUDE_DIR/templates"
  cp -a "$HERE/project-template" "$CLAUDE_DIR/templates/product-brand-project"
  install -m 755 "$HERE/project-init.sh" "$BIN_DIR/agent-project-init"
  log "template -> $CLAUDE_DIR/templates/product-brand-project, initializer -> $BIN_DIR/agent-project-init"
}

# ---------- GitHub access: gh login + kit deploy key ----------
setup_github() {
  if have gh && ! gh auth status >/dev/null 2>&1; then
    if [ -t 0 ] && [ -t 1 ]; then
      log "gh login (device code: open the URL it prints on any machine)"
      gh auth login --hostname github.com --git-protocol https --web || warn "gh login skipped"
    else
      warn "gh not logged in and no terminal: set GH_TOKEN or run 'gh auth login' later"
    fi
  fi
  [ "$PUSH_KEY" = "1" ] || { log "kit deploy key skipped (--no-push-key)"; return 0; }
  git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1 || { warn "kit is not a git clone: no deploy key"; return 0; }
  log "kit deploy key"
  local rc=0
  "$BIN_DIR/agent-lessons" push-key --repo "$HERE" || rc=$?
  case "$rc" in
    0) ;;
    3) warn "add the deploy key shown above, then run: agent-lessons check-push" ;;
    *) warn "deploy key step failed (rc=$rc): see output above" ;;
  esac
}

# ---------- verify ----------
verify_kit() { # C: kit clone current, push access, mirror workflow
  local slug behind conc
  if ! git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1; then warn "kit is not a git clone: update with install.sh is off"; return 0; fi
  ok "kit is a git clone"
  if git -C "$HERE" fetch -q origin 2>/dev/null; then
    behind="$(git -C "$HERE" rev-list --count "HEAD..@{u}" 2>/dev/null || echo 0)"
    if [ "$behind" = "0" ]; then ok "kit up to date with origin"; else warn "kit is $behind commit(s) behind: run $HERE/install.sh"; fi
  else warn "cannot reach kit origin (offline?)"; fi
  if [ "$PUSH_KEY" = "1" ]; then
    if "$BIN_DIR/agent-lessons" check-push --repo "$HERE" >/dev/null 2>&1; then ok "kit push over SSH (dry run)"
    else warn "kit push not ready: agent-lessons check-push"; fi
  fi
  slug="$(git -C "$HERE" remote get-url origin | sed -E 's#^(https://github\.com/|git@github\.com:)##; s#\.git$##')"
  if have gh && gh auth status >/dev/null 2>&1; then
    conc="$(gh run list -R "$slug" --workflow mirror-sync.yml -L 1 --json conclusion --jq '.[0].conclusion' 2>/dev/null || true)"
    case "$conc" in
      success) ok "mirror-sync workflow: last run success" ;;
      "") warn "mirror-sync workflow: no run found" ;;
      *) warn "mirror-sync workflow: last run $conc (check FORGEJO_TOKEN)" ;;
    esac
  fi
}

verify() {
  local fail=0 plugins
  ok()  { printf '  \033[32mPASS\033[0m %s\n' "$*"; }
  bad() { printf '  \033[31mFAIL\033[0m %s\n' "$*"; fail=1; }
  chk() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }

  log "verify"
  plugins="$(claude plugin list 2>/dev/null || true)"
  chk "claude runs" claude --version
  local want=(superpowers@superpowers-dev ponytail@ponytail graphify@graphify i-have-adhd@i-have-adhd diagram-design@diagram-design)
  [ "$WITH_TOB" = "1" ] && want+=(differential-review@trailofbits insecure-defaults@trailofbits supply-chain-risk-auditor@trailofbits)
  for p in "${want[@]}"; do
    if grep -q "$p" <<<"$plugins"; then ok "plugin $p"; else bad "plugin $p"; fi
  done
  for p in "ecc@" "mattpocock-skills@" "superpowers@claude-plugins-official" "static-analysis@trailofbits" "gh-cli@trailofbits"; do
    if grep -q "$p" <<<"$plugins"; then bad "must NOT be installed: $p"; else ok "absent: $p"; fi
  done
  chk "rtk works (rtk gain)"   rtk gain
  chk "graphify CLI"           graphify --help
  chk "gitleaks $GITLEAKS_V"   tool_is gitleaks "$GITLEAKS_V"
  chk "osv-scanner $OSV_V"     tool_is osv-scanner "$OSV_V" --version
  chk "opengrep $OPENGREP_V"   tool_is opengrep "$OPENGREP_V" --version
  chk "lefthook $LEFTHOOK_V"   tool_is lefthook "$LEFTHOOK_V"
  chk "zizmor $ZIZMOR_PY"      tool_is zizmor "$ZIZMOR_PY" --version
  chk "agent-project-init"     test -x "$BIN_DIR/agent-project-init"
  chk "agent-lessons"          test -x "$BIN_DIR/agent-lessons"
  chk "stack lessons inbox"    test -f "$CLAUDE_DIR/agent-stack/lessons-inbox.md"
  local sk=(grilling domain-modeling grill-with-docs deployment-patterns canary-watch lesson)
  [ "$WITH_RETRO" = "1" ] && sk+=(retro writing-for-agents)
  [ "$WITH_ICM" = "1" ] && sk+=(icm-architect)
  for s in "${sk[@]}"; do chk "skill $s" test -f "$CLAUDE_DIR/skills/$s/SKILL.md"; done
  chk "global CLAUDE.md v3 core" grep -q "agent-stack: global rules v3 core" "$CLAUDE_DIR/CLAUDE.md"
  chk "MAIN.md installed"      test -s "$CLAUDE_DIR/agent-stack/MAIN.md"
  chk "MAIN.md hook once"      jq -e '[.hooks.SessionStart[]?.hooks[]?.command | select(contains("agent-stack/MAIN.md"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "token env"              jq -e '.env.PONYTAIL_MAP == "0" and .env.GRAPHIFY_HOOK_NUDGE_CAP == "1"' "$CLAUDE_DIR/settings.json"
  chk "CLAUDE.md imports RTK.md" grep -q "^@RTK.md" "$CLAUDE_DIR/CLAUDE.md"
  chk "settings env"           jq -e '.env.PONYTAIL_QUIET_STARTUP == "1"' "$CLAUDE_DIR/settings.json"
  chk "deny guards"            jq -e --argjson d "$PERM_DENY" '[$d[] as $x | (.permissions.deny | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "ask guards"             jq -e --argjson a "$PERM_ASK"  '[$a[] as $x | (.permissions.ask  | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "carve-out after rule"   jq -e '(.permissions.deny | index(["Read(!**/.env.example)"])) > (.permissions.deny | index(["Read(**/.env.*)"]))' "$CLAUDE_DIR/settings.json"
  chk "allow rules (git, gh, agent-secrets)" jq -e --argjson a "$PERM_ALLOW" '[$a[] as $x | (.permissions.allow | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "retired git asks removed" jq -e --argjson r "$PERM_ASK_RETIRED" '[$r[] as $x | ((.permissions.ask // []) | index([$x])) == null] | all' "$CLAUDE_DIR/settings.json"
  chk "agent-guard hook once"  jq -e '[.hooks.PreToolUse[]?.hooks[]?.command | select(contains("agent-guard"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "sandbox on, auto-allow, strict, required" jq -e '.sandbox.enabled == true and .sandbox.autoAllowBashIfSandboxed == true and .sandbox.allowUnsandboxedCommands == false and .sandbox.failIfUnavailable == true' "$CLAUDE_DIR/settings.json"
  chk "sandbox excluded commands" jq -e --argjson sb "$SANDBOX_ADD" '[$sb.excludedCommands[] as $x | (.sandbox.excludedCommands | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "sandbox credential env denies" jq -e --argjson sb "$SANDBOX_ADD" '[$sb.credentials.envVars[].name as $n | any(.sandbox.credentials.envVars[]; .name == $n)] | all' "$CLAUDE_DIR/settings.json"
  chk "bubblewrap sandbox works" bwrap_works
  chk "socat"                  have socat
  local cv; cv="$(claude --version 2>/dev/null | awk '{print $1}')"
  if version_ge "${cv:-0}" "$CLAUDE_MIN"; then ok "claude $cv (>= $CLAUDE_MIN)"; else bad "claude ${cv:-none} (want >= $CLAUDE_MIN): claude update"; fi
  chk "fnox $FNOX_V"           tool_is fnox "$FNOX_V" --version
  chk "agent-guard"            test -x "$BIN_DIR/agent-guard"
  chk "agent-secrets"          test -x "$BIN_DIR/agent-secrets"
  if "$BIN_DIR/agent-secrets" doctor >/dev/null 2>&1; then ok "agent-secrets doctor"; else bad "agent-secrets doctor (run it for details)"; fi
  local n; n="$(grep -o 'rtk hook claude' "$CLAUDE_DIR/settings.json" | wc -l)"
  if [ "$n" -eq 1 ]; then ok "rtk hook appears once"; else bad "rtk hook appears $n times (want 1)"; fi
  if [ "$ADHD_MODE" = "full" ]; then chk "adhd full mode flag" test -f "$CLAUDE_DIR/.i-have-adhd-always"
  else chk "adhd compact mode (no flag)" test ! -e "$CLAUDE_DIR/.i-have-adhd-always"; fi
  log "token audit"
  if "$BIN_DIR/agent-token-audit" --global; then ok "token budgets"; else bad "token budgets (see agent-token-audit output)"; fi
  chk "project template"       test -f "$CLAUDE_DIR/templates/product-brand-project/CLAUDE.md"
  if have gh && gh auth status >/dev/null 2>&1; then ok "gh logged in"; else warn "gh not logged in (PRs from the agent will fail)"; fi
  if [ -n "${ANTHROPIC_API_KEY:-}" ] || [ -s "$CLAUDE_DIR/.credentials.json" ]; then ok "claude login found"
  else warn "claude not logged in yet: run 'claude' once"; fi
  log "kit repo"
  verify_kit
  [ "$fail" -eq 0 ] && log "all checks passed" || die "some checks failed (see 04-verify.md)"
}

main() {
  local only_verify=0 prereqs=0
  PUSH_KEY="${PUSH_KEY:-1}"
  for a in "$@"; do
    case "$a" in
      --verify) only_verify=1 ;;
      --install-prereqs) prereqs=1 ;;
      --no-push-key) PUSH_KEY=0 ;;
      *) die "unknown option: $a" ;;
    esac
  done
  [ "$only_verify" = "1" ] && { verify; exit; }
  [ "$prereqs" = "1" ] && install_prereqs
  check_prereqs
  install_rtk
  install_graphify_cli
  install_security_tools
  install_plugins
  install_skills
  install_config
  setup_github
  verify
  log "done. Start a NEW claude session so hooks and skills load. In each repo: agent-project-init"
}
# Sourcing (tests) defines the functions without running anything.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
