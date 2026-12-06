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
# Flags are passed to bootstrap.sh: --install-prereqs, --no-push-key, --verify, --auto-update, --no-auto-update.
# How to upgrade a server, and the daily auto-update: UPGRADE.md.
# Env:
#   AGENT_STACK_DIR       kit folder (default ~/agent-stack)
#   AGENT_STACK_REPO_URL  clone URL (default the GitHub repo below)
#   AGENT_STACK_REF       branch (default main)
#   GH_TOKEN              optional: no prompt for gh login; with repo admin it also adds the deploy key
#
# bootstrap.sh sources this file with AGENT_STACK_LIB=1 to reuse the system package helpers.
# Distro detection follows tailscale/scripts/installer.sh: /etc/os-release ID (+ ID_LIKE), then
# root, sudo or doas. Supported: Debian/Ubuntu, Fedora/RHEL/Rocky/Alma/Amazon Linux 2023,
# openSUSE/SLES, Arch, Alpine. Other distros get the package list to install by hand.
set -eu

log() { printf '\033[1;34m[agent-stack]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }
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
    apt:ssh|apt:ssh-keygen) echo openssh-client ;;
    dnf:ssh*|yum:ssh*|zypper:ssh*) echo openssh-clients ;;
    pacman:ssh*)          echo openssh ;;
    apk:ssh)              echo openssh-client-default ;;
    apk:ssh-keygen)       echo openssh-keygen ;;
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
    zypper) as_root zypper --non-interactive install --no-recommends "$@" ;;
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

BASE_CMDS="git curl jq bash tar gzip python3 ssh ssh-keygen"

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

# ---------- installer ----------
main() {
  DIR="${AGENT_STACK_DIR:-$HOME/agent-stack}"
  URL="${AGENT_STACK_REPO_URL:-https://github.com/maliktuwaidan/agentic-project-setup.git}"
  REF="${AGENT_STACK_REF:-main}"

  check_platform
  case " $* " in
    *" --install-prereqs "*) sys_install_base ;;
    *) for c in git bash; do have "$c" || die "$c missing: install it, or run with --install-prereqs"; done ;;
  esac

  if [ -d "$DIR/.git" ]; then
    [ -z "$(git -C "$DIR" status --porcelain)" ] || die "$DIR has local changes: commit or stash them first"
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
  if [ ! -t 0 ] && (: </dev/tty) 2>/dev/null; then exec bash "$DIR/bootstrap.sh" "$@" </dev/tty; fi
  exec bash "$DIR/bootstrap.sh" "$@"
}

[ -n "${AGENT_STACK_LIB:-}" ] || main "$@"
