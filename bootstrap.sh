#!/usr/bin/env bash
# shellcheck disable=SC2034  # *_SHA_<arch> vars are read through indirect expansion ${!name}
# agent-stack v4 bootstrap: Claude Code + superpowers, ponytail, RTK OSS, graphify,
# diagram-design, mattpocock grilling, ECC deploy skills, i-have-adhd, icm-architect,
# Trail of Bits security skills, server security tools, permissions (all Bash allowed, no sandbox),
# secrets (fnox + agent-secrets),
# and agent-project-init (per-project, only the components a repo needs).
#
# Usage (install.sh clones or updates the kit, then runs this):
#   ./bootstrap.sh                    install or update (idempotent)
#   ./bootstrap.sh --install-prereqs  also install git, curl, jq (distro packages), gh, Node LTS (pinned), uv, Claude Code
#   ./bootstrap.sh --no-push-key      skip the kit deploy key (server never sends stack lessons)
#   ./bootstrap.sh --auto-update      turn on the daily kit update (agent-stack-update); --no-auto-update turns it off;
#   ./bootstrap.sh --token-report     turn on the weekly agent-token-usage report; --no-token-report turns it off;
#                                     without either flag the server keeps its current choice (UPGRADE.md)
#   ./bootstrap.sh --private-repos    private repos, other forges or private deps here: installs forge (pinned);
#                                     --no-private-repos turns it off; asked once with a terminal; kept until changed
#   ./bootstrap.sh --gh-git           git uses the gh login on github.com (gh auth setup-git); --no-gh-git: off
#   ./bootstrap.sh --no-bypass        new sessions start in permission mode auto; --bypass: in bypassPermissions (default,
#                                     decision 68; not as root); kept until changed
#   ./bootstrap.sh --verify           run the checks only
#   ./bootstrap.sh --no-report        no automatic failure reports (GitHub issue on the kit repo); --report turns them
#                                     back on; kept until changed. Env AGENT_STACK_REPORT=0|1 for one run (report.sh)
#
# GitHub access step: gh login (GH_TOKEN, or device code when a terminal is open), then
# 'agent-lessons push-key' (adds the key itself when gh is repo admin). Never blocks without a terminal.
#
# Options (env):
#   WITH_RETRO=0       skip /retro + writing-for-agents
#   WITH_HICCUP_HOOKS=0  no async hooks for agent-hiccups (waits, API errors, denials); the transcript scan still runs
#   ADHD_MODE=full     inject the full i-have-adhd skill every session (~1900 tok); kept on later updates;
#                      default 'compact' keeps its rules inside MAIN.md (~250 tok)
#   WITH_TOB=0         skip Trail of Bits security plugins
#   WITH_ICM=0         skip the icm-architect skill (ICM workspaces)
# Chromium for web e2e and Playwright MCP is required on glibc servers (decision 42): install and verify fail
# without it. --no-chromium turns it off on a server with no web repos; --chromium back on; kept until changed.
set -euo pipefail

# ---------- pinned versions (reviewed 2026-12-19) ----------
SUPERPOWERS_REF="v7.1.0"   # 2026-12-11; brainstorming headings that MAIN.md 2.5 names are unchanged
PONYTAIL_REF="v5.4.0"      # 2026-12-12
GRAPHIFY_REF="v0.9.134"   # the copied /graphify skill; keep it at GRAPHIFY_PY. A stray old tag v1.0.0 (2026-04) exists: never bump to it
GRAPHIFY_PY="0.9.134"      # 2026-12-26 (0.9.135 to 0.9.137 of 2026-12-27 and 28 wait for the 3-day rule); the CLI, also run by the 3 hooks
ADHD_REF="v0.5.0"        # hook flag lookup only vs v0.4.1; bumped 2026-12-07, 1 day old (owner exception to the 3-day rule)
DIAGRAM_REF="bba73a8115d619bf7b48256b1bf81d5351f26463"  # cathrynlavery/diagram-design: no tags upstream, pinned by commit SHA; bumped 2026-12-07, 1 day old (owner exception to the 3-day rule)
TOB_REF="149d7b21f4067765b82e67029730b42d228ef4b4"      # trailofbits/skills: no tags upstream, pinned by commit SHA
MATTPOCOCK_REF="v1.3.2"
ECC_REF="v2.2.3"
RTK_REF="v1.4.0"   # 2026-12-16
RTK_INSTALL_SHA="421809b558208d823054754db0dafcbf2b47cdf1fee8b78dc7232066048dd844"   # sha256 of install.sh at the tag (same script at v1.3.0 and v1.4.0, hashed 2026-12-19); the script checks the binary against the release checksums.txt
ICM_REF="8bc2f5610d3843b3ffa31a142effe6b6337fef3c"  # RinDig/icm-architect: no tags upstream, pinned by commit SHA
ZIZMOR_PY="1.33.1"
PILLOW_PY="13.0.0"      # agent-image-fit (decision 63), in its own venv
GRAPHIFY_PYREQ=">=3.11.5,<3.15"  # graphify deps (tree-sitter) ship wheels up to 3.14; uv fetches one if the distro has none

# security tools: version + sha256 per arch (x86_64 | aarch64), checked against upstream checksum files
GITLEAKS_V="8.30.1"
GITLEAKS_SHA_x86_64="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
GITLEAKS_SHA_aarch64="e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080"
OSV_V="2.8.1"             # 2026-12-22; osv-scanner_SHA256SUMS
OSV_SHA_x86_64="57f5f728d1d2e5fe74c38e9e900d3ce707316b206360cfc3a798eb997d183b1f"
OSV_SHA_aarch64="883a9bd165b837e92a745ec87d7a307d663420009f553d1a78415a399a7d63fc"
OPENGREP_V="1.33.1"       # v2.x tags exist upstream but have no release binaries yet (v2.2.0 checked 2026-12-29: 404)
OPENGREP_SHA_x86_64="46e8133cc490f9f50518061590ce2f6be5a08afaeda034471c0ceda4b3899808"
OPENGREP_SHA_aarch64="d1433f63a90b8bc0b6ad4b498a13b372b856ce9a754a43484ba4920fe2d76dcf"
LEFTHOOK_V="2.3.3"        # 2026-12-14; lefthook_checksums.txt
LEFTHOOK_SHA_x86_64="bea48e8c288466c8cd8a4dfbda120ccbab011c69d1b567f799f9f439f1df62f8"
LEFTHOOK_SHA_aarch64="d36fc356dc23507eff3f414906fa14a6a2c4a5a869ca2db971fcdf6d40150a20"
OPENGREP_MUSL_SHA_x86_64="aa03c3bfff105dc122cbbe6e239dc39a5cae486f1837bba3af7a16bca173f8d6"   # musllinux build (Alpine)
OPENGREP_MUSL_SHA_aarch64="17c6917b53d8f8af794d8effb13c1a068018c602435d33fefc105aaa23d96f4b"

# prereqs as user-space binaries in ~/.local (same on every distro, no root): --install-prereqs
GH_V="2.108.0"        # cli/cli gh_<v>_checksums.txt; released 2026-12-16, bumped 2026-12-19 (3-day rule)
GH_SHA_x86_64="09e70fd99387e52be0194131aafbac111d3404970ccc0a936f77654bba5f691e"
GH_SHA_aarch64="46bb1b078dc84ce817b6a14dc1eeb3e1d7c7e6c16f61a84b73ed8a2f4466df02"
NODE_V="24.23.0"      # LTS until 2028-04-30; nodejs.org SHASUMS256.txt; glibc only (musl: distro nodejs package)
PLAYWRIGHT_V="1.66.0"   # server Chromium for web e2e (decision 40); keep equal to project-init.sh PLAYWRIGHT_V
PW_MCP_V="0.0.88"       # Playwright MCP: its Chromium is installed too (decision 41); keep equal to project-init.sh PW_MCP_V
                      # Node 25+ tarballs link libatomic.so.1, missing on minimal servers: bump with that package
NODE_SHA_x86_64="87245483164e626bcc267117435d5642609c53df37a26cc51d9545cc9956b49a"
NODE_SHA_aarch64="bf65da170e4379961830989f2ae8e56cc537797ff836568da955ea66a267a7fd"
FORGE_V="0.11.0"          # git-pkgs/forge (MIT): checksums.txt is cosign-signed upstream; static Go binary (musl too);
                          # installed only when private repos are on (--private-repos). Tag 2026-11-06. 0.12.0 (2026-12-23) is held: it changes host and token lookup, test on a real forge first (04-verify.md C22).
FORGE_SHA_x86_64="0c1f9e8753d2f6439bec86abb3f41ab0e58ea943fb0cda467cdce2d74475905d"
FORGE_SHA_aarch64="9387570335066003a142d9e77f9a7e811c4e587e140f414edad04db4dbe57f9d"
FNOX_V="1.51.0"           # no upstream checksum file: sha256 taken from the release assets on 2026-12-05; newer (1.56.0 on 2026-12-29) waits for a `gh attestation verify`
FNOX_SHA_x86_64="4189a764686b6b0d1fef7c5001edb52f3f797fb66e7c64b2a8a2e6d1832e3fc9"
FNOX_SHA_aarch64="b3146b9a6fa997e7a009452e28bc3a40e1bfd5cf292a6a4887095f31037ef603"
FNOX_MUSL_SHA_x86_64="8035a2284187a7bdeb357128edabf455bbb685145ed3dca6b4f3264f3a4d88fa"   # musl build (Alpine)
FNOX_MUSL_SHA_aarch64="a0f772d47161c885ca19ba143b3273ccea2dc9390668fc85a4fd9d708dbd49f9"
CLAUDE_MIN="2.1.285"      # tested minimum (the default permission mode in user settings); older: warn only

WITH_RETRO="${WITH_RETRO:-1}"
WITH_HICCUP_HOOKS="${WITH_HICCUP_HOOKS:-1}"
ADHD_MODE="${ADHD_MODE:-}"   # empty: keep the mode the server has
WITH_TOB="${WITH_TOB:-1}"
WITH_ICM="${WITH_ICM:-1}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
BIN_DIR="$HOME/.local/bin"
SRC_DIR="$HOME/.local/share/agent-stack/src"
STAMP="$(date +%Y%m%d-%H%M%S)"
KEEP_BACKUPS=5
BACKUP_DIR="$CLAUDE_DIR/backup-agent-stack-$STAMP"
ARCH="$(uname -m)"; [ "$ARCH" = "arm64" ] && ARCH="aarch64"
export PATH="$BIN_DIR:$PATH"

# system package helpers (pkg_type, pkg_install, sys_install_base, as_root, is_musl) live in install.sh
# shellcheck source=install.sh
AGENT_STACK_LIB=1 . "$HERE/install.sh"

log()  { printf '\033[1;34m[agent-stack]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2
         fail_ctx "${BASH_SOURCE[1]##*/}:${BASH_LINENO[0]} ${FUNCNAME[1]:-main}"; FAIL_MSG="$*"; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------- failure report: summary only (report_save in install.sh), sent by report.sh ----------
fail_ctx() { # fail_ctx <file:line function>: where it failed, and the main step that was running
  local i
  FAIL_WHERE="$1" FAIL_STEP=main
  for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do
    [ "${FUNCNAME[$i]}" = main ] || continue
    case "${FUNCNAME[$((i - 1))]}" in fail_ctx|die|on_err) ;; *) FAIL_STEP="${FUNCNAME[$((i - 1))]}" ;; esac
    break
  done
}
on_err() { # ERR trap: remember the failed command (name only, never its arguments)
  fail_ctx "${BASH_SOURCE[1]##*/}:$1 ${FUNCNAME[1]:-main}"
  case "$2" in *=*) FAIL_CMD="(variable assignment)" ;; *) FAIL_CMD="$2" ;; esac
}
on_exit() { # EXIT trap: a failed run saves a summary; every run sends waiting summaries when gh can
  case "$1" in
    0|130|143) ;;   # 130, 143: stopped by the owner
    *) report_save "${FAIL_STEP:-main}" "$1" "${FAIL_MSG:-command failed: ${FAIL_CMD:-?}}" "${FAIL_WHERE:-?}" "$HERE" || true ;;
  esac
  bash "$HERE/report.sh" send || true
}

backup() { # backup <path>
  [ -e "$1" ] || return 0
  mkdir -p "$BACKUP_DIR"
  cp -a "$1" "$BACKUP_DIR/"
  log "backed up $1 -> $BACKUP_DIR/"
}

prune_backups() { # keep the newest $KEEP_BACKUPS backup folders; never one that holds a moved user skill
  local d all=() n
  for d in "$CLAUDE_DIR"/backup-agent-stack-*; do
    [ -d "$d" ] && [ ! -d "$d/skills" ] && all+=("$d")
  done
  n=$(( ${#all[@]} - KEEP_BACKUPS ))
  [ "$n" -gt 0 ] || return 0
  rm -rf -- "${all[@]:0:$n}"
  log "removed $n old backup folder(s), kept the newest $KEEP_BACKUPS"
}

install_lock() { # install_lock <seconds>: one install per server; two runs broke each other's source-cache clones
  have flock || return 0
  mkdir -p "$SRC_DIR"
  exec 7>"$(dirname "$SRC_DIR")/install.lock"
  flock -n 7 && return 0
  log "another agent-stack install is running: waiting up to $1 s"
  flock -w "$1" 7 || die "another agent-stack install is still running: rerun when it ends"
}

# ---------- parts (each file stays under 5,000 tok) ----------
# shellcheck source=lib/bootstrap-tools.sh
. "$HERE/lib/bootstrap-tools.sh"
# shellcheck source=lib/bootstrap-browser.sh
. "$HERE/lib/bootstrap-browser.sh"
# shellcheck source=lib/bootstrap-plugins.sh
. "$HERE/lib/bootstrap-plugins.sh"
# shellcheck source=lib/bootstrap-config.sh
. "$HERE/lib/bootstrap-config.sh"
# shellcheck source=lib/bootstrap-mode.sh
. "$HERE/lib/bootstrap-mode.sh"
# shellcheck source=lib/bootstrap-image.sh
. "$HERE/lib/bootstrap-image.sh"
# shellcheck source=lib/bootstrap-style.sh
. "$HERE/lib/bootstrap-style.sh"
# shellcheck source=lib/bootstrap-rules.sh
. "$HERE/lib/bootstrap-rules.sh"
# shellcheck source=lib/bootstrap-verify.sh
. "$HERE/lib/bootstrap-verify.sh"
# shellcheck source=lib/bootstrap-access.sh
. "$HERE/lib/bootstrap-access.sh"

record_installed() { # the commit agent-stack-update compares with origin; no git: empty, so it installs again
  local st="${XDG_STATE_HOME:-$HOME/.local/state}/agent-stack"
  mkdir -p "$st"
  printf '%s\n' "$KIT_SHA" > "$st/installed-sha" || true
}

link_rtk_hook() { # the link named rtk of RTK_HOOK_CMD; ln -sfn puts it inside a folder of that name and still succeeds
  local l="$HOME/.local/share/agent-stack/rtk-hook/rtk"
  if [ -d "$l" ] && [ ! -L "$l" ]; then
    [ ! -L "$l/agent-rtk-hook" ] || rm -f "$l/agent-rtk-hook"   # put there by an earlier install
    rmdir "$l" 2>/dev/null || die "$l must be a link, but it is a folder that holds files: move it away, then install again"
  fi
  mkdir -p "${l%/*}"
  ln -sfn "$BIN_DIR/agent-rtk-hook" "$l"
}

main() {
  KIT_SHA="$(git -C "$HERE" rev-parse HEAD 2>/dev/null)" || KIT_SHA=""   # read first: the clone can move during the install
  local only_verify=0 prereqs=0 auto="" priv="" ghgit="" tokrep="" chrom="" byp=""
  PUSH_KEY="${PUSH_KEY:-1}"
  for a in "$@"; do
    case "$a" in
      --verify) only_verify=1 ;;
      --install-prereqs) prereqs=1 ;;
      --no-push-key) PUSH_KEY=0 ;;
      --auto-update) auto=on ;;
      --no-auto-update) auto=off ;;
      --token-report) tokrep=on ;;
      --no-token-report) tokrep=off ;;
      --report|--no-report) ;;
      --private-repos) priv=on ;;
      --no-private-repos) priv=off ;;
      --gh-git) ghgit=on ;;
      --no-gh-git) ghgit=off ;;
      --chromium) chrom=on ;;
      --no-chromium) chrom=off ;;
      --bypass) byp=on ;;
      --no-bypass) byp=off ;;
      *) die "unknown option: $a" ;;
    esac
  done
  [ "$only_verify" = "1" ] && { verify; exit; }
  REPORT_FLAGS="$*"
  report_choice "$@"
  set -E   # the ERR trap also runs inside functions
  trap 'on_err "$LINENO" "${BASH_COMMAND%% *}"' ERR
  trap 'on_exit "$?"' EXIT
  install_lock 900
  [ "$prereqs" = "1" ] && install_prereqs
  check_prereqs
  install_rtk
  install_graphify_cli
  install_security_tools
  install_browsers "$prereqs" "$chrom"
  install_plugins
  install_skills
  install_agents
  install_config
  install_permission_mode "$byp"
  install_output_style
  install_image_fit
  setup_access "$priv" "$ghgit"
  setup_auto_update "$auto"
  setup_token_report "$tokrep"
  prune_backups
  setup_github
  verify
  record_installed   # last: set -e stops a failed run before this
  log "done. Start a NEW claude session so hooks and skills load. In each repo: agent-project-init"
}
# Sourcing (tests) defines the functions without running anything.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
