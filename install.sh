#!/bin/sh
# agent-stack installer: clone the kit (new server) or fast-forward it (update), then run bootstrap.
# POSIX sh, so it also runs on Alpine (busybox sh) and dash before bash is installed.
#
# New server (any supported distro, normal user with sudo or doas, or root):
#   curl -fsSL https://raw.githubusercontent.com/maliktuwaidan/agentic-project-setup/main/install.sh \
#     | sh -s -- --install-prereqs
#   No curl (Alpine): wget -qO- <same URL> | sh -s -- --install-prereqs
# Update:
#   ~/agent-stack/install.sh
#
# Flags are passed to bootstrap.sh: --install-prereqs, --no-push-key, --verify, --auto-update, --no-auto-update,
# --private-repos, --no-private-repos, --gh-git, --no-gh-git, --chromium, --no-chromium, --token-report, --no-token-report,
# --report, --no-report.
# How to upgrade a server, and the daily auto-update: UPGRADE.md.
# A failed run saves a short summary (no logs) and sends it as a GitHub issue on the kit repo
# when gh is logged in (report.sh). --no-report turns this off (kept until --report).
# Env:
#   AGENT_STACK_DIR       kit folder (default ~/agent-stack)
#   AGENT_STACK_REPO_URL  clone URL (default the GitHub repo below)
#   AGENT_STACK_REF       branch (default main)
#   AGENT_STACK_REPORT    0 or 1: failure reports off or on for this run only
#   GH_TOKEN              optional: no prompt for gh login; with repo admin it also adds the deploy key
#
# bootstrap.sh sources this file with AGENT_STACK_LIB=1 to reuse the system package helpers.
# Distro detection follows tailscale/scripts/installer.sh: /etc/os-release ID (+ ID_LIKE), then
# root, sudo or doas. Supported: Debian/Ubuntu, Fedora/RHEL/Rocky/Alma/Amazon Linux 2023,
# openSUSE/SLES, Arch, Alpine. Other distros get the package list to install by hand.
set -eu

log() { printf '\033[1;34m[agent-stack]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; FAIL_MSG="$*"; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------- system packages (shared with bootstrap.sh) ----------
as_root() { # run a command as root: directly, else sudo, else doas
  if [ "$(id -u)" -eq 0 ]; then "$@"
  elif have sudo; then sudo "$@"
  elif have doas; then doas "$@"
  else die "need root for system packages: install sudo or doas, or run as root"; fi
}

is_musl() { # true on musl libc (Alpine, Void musl)
  for _f in /lib/ld-musl-*; do [ -e "$_f" ] && return 0; done
  return 1
}

os_info() { # prints "ID ID_LIKE VERSION_ID" from /etc/os-release
  [ -r /etc/os-release ] || { echo "unknown"; return 0; }
  # shellcheck disable=SC1091
  (. /etc/os-release; echo "${ID:-unknown} ${ID_LIKE:-} ${VERSION_ID:-}")
}

pkg_type() { # apt | dnf | yum | zypper | pacman | apk | unknown
  for _w in $(os_info); do
    case "$_w" in
      debian|ubuntu) have apt-get && { echo apt; return; } ;;
      fedora|rhel|centos|rocky|almalinux|amzn|ol)
        if have dnf; then echo dnf; return; elif have yum; then echo yum; return; fi ;;
      suse|opensuse|opensuse-leap|opensuse-tumbleweed|sles|sled) have zypper && { echo zypper; return; } ;;
      arch|archarm|manjaro|endeavouros|cachyos) have pacman && { echo pacman; return; } ;;
      alpine|postmarketos) have apk && { echo apk; return; } ;;
    esac
  done
  for _p in apt-get:apt dnf:dnf yum:yum zypper:zypper pacman:pacman apk:apk; do
    have "${_p%%:*}" && { echo "${_p#*:}"; return; }
  done
  echo unknown
}

pkg_name() { # pkg_name <type> <command>: package that provides <command>
  case "$1:$2" in
    *:python3)            [ "$1" = pacman ] && echo python || echo python3 ;;
    apt:ssh|apt:ssh-keygen|apt:ssh-agent) echo openssh-client ;;
    dnf:ssh*|yum:ssh*|zypper:ssh*) echo openssh-clients ;;
    pacman:ssh*)          echo openssh ;;
    apk:ssh)              echo openssh-client-default ;;
    apk:ssh-keygen)       echo openssh-keygen ;;
    apk:ssh-agent)        echo openssh-client-common ;;
    *)                    echo "$2" ;;
  esac
}

pkg_install() { # pkg_install <package>...: install with the distro package manager
  [ $# -gt 0 ] || return 0
  _t="$(pkg_type)"
  log "installing with $_t: $*"
  case "$_t" in
    apt)    as_root env DEBIAN_FRONTEND=noninteractive apt-get update -y
            as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@" ;;
    dnf)    as_root dnf install -y "$@" ;;
    yum)    as_root yum install -y "$@" ;;
    zypper) _n=0   # a mirror in the middle of a sync gives a broken repo (seen: exit 104, nothing provides git): refresh, try again
            while :; do
              _z=0; as_root zypper --non-interactive install --no-recommends "$@" || _z=$?
              case "$_z" in 0|106) break ;; esac
              _n=$((_n + 1)); [ "$_n" -lt 3 ] || break
              log "zypper exit $_z: refreshing the repos, next try in 30 s ($_n of 2)"
              sleep 30; as_root zypper --non-interactive refresh --force >/dev/null 2>&1 || :
            done
            # 106: some repos could not refresh (mirror outage) and were skipped; the install itself was done
            case "$_z" in 0) ;; 106) log "zypper exit 106: some repos could not refresh, packages installed from the others" ;;
              *) die "zypper failed (exit $_z)" ;; esac ;;
    pacman) as_root pacman -S --needed --noconfirm "$@" \
              || die "pacman failed: run 'sudo pacman -Syu' first (no partial upgrades), then rerun" ;;
    apk)    as_root apk add --no-cache "$@" ;;
    *)      die "unsupported distro ($(os_info)). Install by hand: $*, then rerun without --install-prereqs (see 01-prereqs.md)" ;;
  esac
}

check_platform() { # CPU and libc the pinned binaries and graphify wheels cover
  case "$(uname -m)" in
    x86_64) ;;
    aarch64|arm64)
      # graphify needs tree-sitter grammars: PyPI has no musllinux aarch64 wheels, and the
      # tree-sitter-julia sdist does not build. Checked 2026-12-05.
      ! is_musl || die "musl (Alpine) on arm64 is not supported: graphify needs tree-sitter wheels PyPI does not publish for it. Use Alpine on x86_64, or a glibc distro (Debian, Ubuntu, Fedora, ...) on arm64." ;;
    *) die "unsupported CPU: $(uname -m) (x86_64 or aarch64 only)" ;;
  esac
}

BASE_CMDS="git curl jq bash tar gzip python3 ssh ssh-keygen ssh-agent"

has_ca_bundle() { # Debian/Alpine/Arch, RHEL family, openSUSE
  for _f in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem; do
    [ -s "$_f" ] && return 0
  done
  return 1
}

sys_install_base() { # install only the base commands that are missing; no root prompt when none are
  _t="$(pkg_type)" _pkgs=""
  for _c in $BASE_CMDS; do
    have "$_c" && continue
    _n="$(pkg_name "$_t" "$_c")"
    case " $_pkgs " in *" $_n "*) ;; *) _pkgs="$_pkgs $_n" ;; esac
  done
  # Claude Code native binary on musl links libgcc and libstdc++
  if [ "$_t" = apk ]; then
    for _l in libgcc libstdc++; do apk info -e "$_l" >/dev/null 2>&1 || _pkgs="$_pkgs $_l"; done
  fi
  # --no-install-recommends drops ca-certificates: name it whenever something is installed
  if [ -n "$_pkgs" ] || ! has_ca_bundle; then _pkgs="$_pkgs ca-certificates"; else return 0; fi
  # shellcheck disable=SC2086  # word splitting is wanted: one package per word
  pkg_install $_pkgs
}

# ---------- failure reports (shared with bootstrap.sh; report.sh sends them) ----------
# Variables here start with _r: is_musl and the package helpers use _f, _c and others.
# A failed run keeps a summary in REPORT_DIR, one file per fingerprint (step + distro + kit commit).
# Summary only: step, exit code, message, distro, CPU, kit commit, tool versions. No logs, no host name.
REPORT_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/report"
REPORT_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/agent-stack/reports"

report_on() { # AGENT_STACK_REPORT=0|1 wins for one run, else the remembered choice (default on)
  case "${AGENT_STACK_REPORT:-}" in 0|off|no) return 1 ;; 1|on|yes) return 0 ;; esac
  [ "$(cat "$REPORT_CONF" 2>/dev/null || true)" != off ]
}

report_choice() { # --report / --no-report: remember the choice, kept until changed
  for _a in "$@"; do
    case "$_a" in --report) _r=on ;; --no-report) _r=off ;; *) continue ;; esac
    [ "$(cat "$REPORT_CONF" 2>/dev/null || true)" = "$_r" ] && continue
    mkdir -p "${REPORT_CONF%/*}" && echo "$_r" > "$REPORT_CONF"
    log "failure reports: $_r (kept until changed)"
  done
}

report_redact() { # stdin -> one line: no home path, user or host name, token-like values; max 300 chars
  _r_h="$(uname -n 2>/dev/null || true)"
  case " $(os_info) localhost " in *" $_r_h "*) _r_h="" ;; esac
  [ "${#_r_h}" -ge 4 ] || _r_h=""
  tr '\n\r\t' '   ' | {
    if [ -n "${HOME:-}" ] && [ "$HOME" != / ]; then sed "s#$HOME#~#g"; else cat; fi
  } | {
    if [ -n "$_r_h" ]; then sed "s#$(printf '%s' "$_r_h" | sed 's/[.]/[.]/g')#<host>#g"; else cat; fi
  } | sed -E \
    -e 's#/(home|Users)/[^/ ]+#/\1/<user>#g' \
    -e 's#://[^/ @]+@#://<cred>@#g' \
    -e 's#(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|sk-ant-)[A-Za-z0-9_-]+#<token>#g' \
    -e 's#AKIA[0-9A-Z]{16}#<token>#g' \
    -e 's#([A-Za-z_]*([Tt][Oo][Kk][Ee][Nn]|[Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd]|[Ss][Ee][Cc][Rr][Ee][Tt]|[Kk][Ee][Yy])[A-Za-z_]*)=[^ ]+#\1=<redacted>#g' \
    | cut -c1-300
}

report_save() { # report_save <step> <exit code> <message> <where> <kit dir>
  report_on || return 0
  mkdir -p "$REPORT_DIR" 2>/dev/null || return 0
  _r_os="$(os_info | tr -s ' ' | sed 's/ $//')" _r_kit=none _r_libc=glibc _r_ct=no _r_v=""
  [ ! -e "$5/.git" ] || _r_kit="$(git -C "$5" rev-parse --short HEAD 2>/dev/null || echo none)"
  _r_fp="$(printf '%s|%s|%s' "$1" "$_r_os" "$_r_kit" | cksum | cut -d' ' -f1)"
  _r_f="$REPORT_DIR/$_r_fp.report"
  _r_seen="$(sed -n 's/^seen=//p' "$_r_f" 2>/dev/null || true)"
  is_musl && _r_libc=musl
  { [ -f /.dockerenv ] || [ -f /run/.containerenv ]; } && _r_ct=yes
  for _r_c in bash git gh node uv claude; do
    have "$_r_c" || continue
    _r_v="$_r_v $_r_c $("$_r_c" --version 2>/dev/null | grep -oE '[0-9]+[.][0-9]+([.][0-9]+)?' | head -n 1 || true),"
  done
  {
    printf 'fp=%s\nseen=%s\ntime=%s\n' "$_r_fp" "$(( ${_r_seen:-0} + 1 ))" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'step=%s\nrc=%s\nmsg=%s\n' "$1" "$2" "$(printf '%s' "$3" | report_redact)"
    printf 'where=%s\nkit=%s (%s)\nos=%s\n' "$4" "$_r_kit" "${AGENT_STACK_REF:-main}" "$_r_os"
    printf 'cpu=%s %s\npkg=%s\ncontainer=%s\n' "$(uname -m)" "$_r_libc" "$(pkg_type)" "$_r_ct"
    printf 'run=%s\nflags=%s\nversions=%s\n' "${AGENT_STACK_RUN:-manual}" \
      "$(printf '%s' "${REPORT_FLAGS:-}" | report_redact)" "${_r_v%,}"
  } > "$_r_f.tmp" && mv "$_r_f.tmp" "$_r_f"
  log "failure summary saved: $_r_f"
}

report_trap() { # EXIT trap of install.sh: a failed run saves a summary and sends it when it can
  case "$1" in 0|130|143) return 0 ;; esac   # 130, 143: stopped by the owner
  report_save "${STEP:-install}" "$1" "${FAIL_MSG:-command failed}" "install.sh ($STEP)" "${DIR:-}" || true
  if [ -f "${DIR:-}/report.sh" ] && have bash; then bash "$DIR/report.sh" send || true; fi
}

# ---------- installer ----------
main() {
  DIR="${AGENT_STACK_DIR:-$HOME/agent-stack}"
  URL="${AGENT_STACK_REPO_URL:-https://github.com/maliktuwaidan/agentic-project-setup.git}"
  REF="${AGENT_STACK_REF:-main}"
  REPORT_FLAGS="$*" STEP=platform
  report_choice "$@"
  trap 'report_trap "$?"' EXIT   # the trap keeps the exit code: report_trap ends without exit

  check_platform
  STEP=base-packages
  case " $* " in
    *" --install-prereqs "*) sys_install_base ;;
    *) for c in git bash; do have "$c" || die "$c missing: install it, or run with --install-prereqs"; done ;;
  esac

  STEP=kit
  if [ -d "$DIR/.git" ]; then
    # untracked files (app worktrees, scratch) stay: the ff-only merge refuses one it would overwrite
    [ -z "$(git -C "$DIR" status --porcelain --untracked-files=no)" ] || die "$DIR has local changes: commit or stash them first"
    log "update $DIR ($REF)"
    git -C "$DIR" fetch -q origin "$REF"
    git -C "$DIR" switch -q "$REF"
    git -C "$DIR" merge -q --ff-only "origin/$REF" || die "cannot fast-forward $REF: fix the kit clone by hand"
  elif [ -e "$DIR" ]; then
    die "$DIR exists but is not a git clone: move it away first"
  else
    log "clone $URL into $DIR"
    git clone -q --branch "$REF" "$URL" "$DIR"
  fi
  log "kit at $(git -C "$DIR" rev-parse --short HEAD)"

  # keep a terminal for prompts (gh device login) even when piped from curl
  # subshell: in POSIX sh a failed redirect on ":" would exit the script
  # only a pipe gets the terminal back: `install.sh </dev/null` runs with no prompt (answers as flags)
  trap - EXIT   # bootstrap.sh reports its own failures
  if [ -p /dev/stdin ] && (: </dev/tty) 2>/dev/null; then exec bash "$DIR/bootstrap.sh" "$@" </dev/tty; fi
  exec bash "$DIR/bootstrap.sh" "$@"
}

[ -n "${AGENT_STACK_LIB:-}" ] || main "$@"
