#!/usr/bin/env bash
# agent-stack bootstrap part: prerequisites, pinned downloads, security tools, RTK, graphify. Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

# ---------- prerequisites ----------
node_ok() { have node && [ "$(node -p 'process.versions.node.split(".")[0]')" -ge 20 ]; }

kit_node_stale() { # the kit's own Node (symlink into ~/.local/share/agent-stack) is not the pinned version
  local t; t="$(readlink "$BIN_DIR/node" 2>/dev/null)" || return 1
  case "$t" in */agent-stack/node-v"$NODE_V"-*) return 1 ;; */agent-stack/node-v*) return 0 ;; *) return 1 ;; esac
}

install_node() { # official tarball, pinned sha256, into ~/.local
  local a=x64 sha="NODE_SHA_$ARCH" dir
  [ "$ARCH" = aarch64 ] && a=arm64
  dir="$HOME/.local/share/agent-stack/node-v$NODE_V-linux-$a"
  if [ ! -x "$dir/bin/node" ]; then
    mkdir -p "$(dirname "$dir")"
    unpack_verified "https://nodejs.org/dist/v$NODE_V/node-v$NODE_V-linux-$a.tar.gz" "${!sha}" "$(dirname "$dir")"
  fi
  "$dir/bin/node" --version >/dev/null 2>&1 || die "node $NODE_V does not run here (missing shared library?): ldd $dir/bin/node"
  mkdir -p "$BIN_DIR"
  for b in node npm npx corepack; do  # corepack left Node in v25: drop a stale kit link
    if [ -e "$dir/bin/$b" ]; then ln -sfn "$dir/bin/$b" "$BIN_DIR/$b"
    else case "$(readlink "$BIN_DIR/$b" 2>/dev/null)" in */agent-stack/node-v*) rm -f "$BIN_DIR/$b" ;; esac; fi
  done
  local old; for old in "$(dirname "$dir")"/node-v*; do [ "$old" = "$dir" ] || rm -rf "$old"; done
  log "node $NODE_V -> $dir"
}

kit_gh_stale() { # gh in ~/.local/bin (where the kit puts it) is older than the pin
  local v; [ -x "$BIN_DIR/gh" ] || return 1
  v="$("$BIN_DIR/gh" --version 2>/dev/null | awk 'NR==1{print $3}')"
  [ -n "$v" ] && ! version_ge "$v" "$GH_V"
}

install_gh() { # official tarball, pinned sha256, into ~/.local/bin
  local a=amd64 sha="GH_SHA_$ARCH" tmp
  [ "$ARCH" = aarch64 ] && a=arm64
  tmp="$(mktemp -d)"
  fetch_verified "https://github.com/cli/cli/releases/download/v$GH_V/gh_${GH_V}_linux_$a.tar.gz" "${!sha}" "$tmp/gh.tgz" "$tmp"
  tar -xzof "$tmp/gh.tgz" -C "$tmp" || { rm -rf "$tmp"; die "cannot unpack gh $GH_V"; }
  mkdir -p "$BIN_DIR"
  install -m 755 "$tmp/gh_${GH_V}_linux_$a/bin/gh" "$BIN_DIR/gh"
  rm -rf "$tmp"
  log "gh $GH_V -> $BIN_DIR/gh"
}

version_ge() { # version_ge <have> <want>: true when have >= want (dotted numbers)
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
}

in_container() { # docker, podman, CI images
  [ -f /.dockerenv ] || [ -f /run/.containerenv ] || grep -qa 'container=' /proc/1/environ 2>/dev/null
}

install_prereqs() {
  check_platform
  log "distro: $(os_info) -> $(pkg_type)$(is_musl && echo ', musl')"
  sys_install_base
  if ! node_ok; then
    if is_musl; then pkg_install nodejs npm; else install_node; fi
  elif kit_node_stale; then install_node
  fi
  if ! have gh || kit_gh_stale; then install_gh; fi
  have uv || run_installer https://astral.sh/uv/install.sh sh
  have claude || run_installer https://claude.ai/install.sh bash stable
}

run_installer() { # run_installer <url> <shell> [arg...]: through a file, a retry inside a pipe could run a half script
  local url="$1" sh="$2" tmp rc=0; shift 2; tmp="$(mktemp)"
  curl -fsSL -o "$tmp" "$url" --retry 6 --retry-connrefused || { rm -f "$tmp"; die "cannot download $url"; }
  "$sh" "$tmp" "$@" </dev/null || rc=$?
  rm -f "$tmp"; return "$rc"
}

check_prereqs() {
  local missing=()
  for c in git curl jq tar gzip node uv claude sha256sum ssh-keygen; do have "$c" || missing+=("$c"); done
  [ ${#missing[@]} -eq 0 ] || die "missing: ${missing[*]}. Run with --install-prereqs or see 01-prereqs.md."
  node_ok || die "Node 20+ required."
  ! kit_node_stale || warn "kit Node is not the pinned $NODE_V: rerun with --install-prereqs"
  ! kit_gh_stale || warn "gh in $BIN_DIR is older than the pinned $GH_V: rerun with --install-prereqs"
  check_platform
  local cv; cv="$(claude --version 2>/dev/null | awk '{print $1}')"
  version_ge "${cv:-0}" "$CLAUDE_MIN" || warn "Claude Code $CLAUDE_MIN+ is the tested minimum (have ${cv:-none}): claude update"
  [ "$(id -u)" -ne 0 ] || warn "running as root: Claude Code config goes to /root/.claude"
  have gh || warn "gh not installed: superpowers cannot open PRs (see 01-prereqs.md)"
  have ssh-keygen || warn "ssh-keygen not installed: no kit deploy key (rerun with --install-prereqs)"
  have ssh-agent || warn "ssh-agent not installed: SSH keys in the store cannot be used (rerun with --install-prereqs)"
  git config --global user.email >/dev/null || warn "git user.email not set: commits will fail"
}

# ---------- downloads with pinned sha256 ----------
fetch_verified() { # fetch_verified <url> <sha256> <out> [dir]: dir, the caller's private folder, is removed when the download fails or is refused
  local tmp; tmp="$(mktemp)"
  # 6 retries wait 1+2+4+8+16+32 s: 3 gave up after 7 s, inside a short outage of the file host
  curl -fsSL -o "$tmp" "$1" --retry 6 --retry-connrefused || { rm -rf "$tmp" ${4:+"$4"}; die "cannot download $1"; }
  echo "$2  $tmp" | sha256sum -c - >/dev/null || { rm -rf "$tmp" ${4:+"$4"}; die "sha256 mismatch for $1"; }
  mv "$tmp" "$3"
}

unpack_verified() { # unpack_verified <url> <sha256> <dir> [file]: a .tar.gz into dir (only file, when given)
  # through a private folder: a fixed name in /tmp can be another user's; -o: root does not restore the archive's owners
  local tmp; tmp="$(mktemp -d)"
  fetch_verified "$1" "$2" "$tmp/a.tgz" "$tmp"
  tar -xzof "$tmp/a.tgz" -C "$3" ${4:+"$4"} || { rm -rf "$tmp"; die "cannot unpack $1"; }
  rm -rf "$tmp"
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
  local sha a tmp
  if tool_is gitleaks "$GITLEAKS_V"; then log "gitleaks $GITLEAKS_V present"; else
    a=x64; [ "$ARCH" = aarch64 ] && a=arm64
    sha="GITLEAKS_SHA_$ARCH"
    unpack_verified "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_V/gitleaks_${GITLEAKS_V}_linux_$a.tar.gz" "${!sha}" "$BIN_DIR" gitleaks
    log "gitleaks $GITLEAKS_V installed"
  fi
  if tool_is osv-scanner "$OSV_V" --version; then log "osv-scanner $OSV_V present"; else
    a=amd64; [ "$ARCH" = aarch64 ] && a=arm64
    sha="OSV_SHA_$ARCH"
    fetch_verified "https://github.com/google/osv-scanner/releases/download/v$OSV_V/osv-scanner_linux_$a" "${!sha}" "$BIN_DIR/osv-scanner"
    chmod +x "$BIN_DIR/osv-scanner"; log "osv-scanner $OSV_V installed"
  fi
  if tool_is opengrep "$OPENGREP_V" --version; then log "opengrep $OPENGREP_V present"; else
    local libc=manylinux; sha="OPENGREP_SHA_$ARCH"
    is_musl && { libc=musllinux; sha="OPENGREP_MUSL_SHA_$ARCH"; }
    a=x86; [ "$ARCH" = aarch64 ] && a=aarch64
    fetch_verified "https://github.com/opengrep/opengrep/releases/download/v$OPENGREP_V/opengrep_${libc}_$a" "${!sha}" "$BIN_DIR/opengrep"
    chmod +x "$BIN_DIR/opengrep"; log "opengrep $OPENGREP_V installed"
  fi
  if tool_is lefthook "$LEFTHOOK_V"; then log "lefthook $LEFTHOOK_V present"; else
    a=x86_64; [ "$ARCH" = aarch64 ] && a=arm64
    sha="LEFTHOOK_SHA_$ARCH"
    tmp="$(mktemp -d)"
    fetch_verified "https://github.com/evilmartians/lefthook/releases/download/v$LEFTHOOK_V/lefthook_${LEFTHOOK_V}_Linux_$a.gz" "${!sha}" "$tmp/lefthook.gz" "$tmp"
    gunzip -c "$tmp/lefthook.gz" > "$tmp/lefthook" || { rm -rf "$tmp"; die "cannot unpack lefthook $LEFTHOOK_V"; }
    mv "$tmp/lefthook" "$BIN_DIR/lefthook"; rm -rf "$tmp"
    chmod +x "$BIN_DIR/lefthook"; log "lefthook $LEFTHOOK_V installed"
  fi
  if tool_is fnox "$FNOX_V" --version; then log "fnox $FNOX_V present"; else
    local flibc=gnu; sha="FNOX_SHA_$ARCH"
    is_musl && { flibc=musl; sha="FNOX_MUSL_SHA_$ARCH"; }
    unpack_verified "https://github.com/jdx/fnox/releases/download/v$FNOX_V/fnox-$ARCH-unknown-linux-$flibc.tar.gz" "${!sha}" "$BIN_DIR" fnox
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
    # a tag can move: run the installer only when it is the script that was pinned
    mkdir -p "$SRC_DIR"
    fetch_verified "https://raw.githubusercontent.com/rtk-ai/rtk/refs/tags/${RTK_REF}/install.sh" "$RTK_INSTALL_SHA" "$SRC_DIR/rtk-install.sh"
    RTK_EDITION=oss RTK_VERSION="$RTK_REF" sh "$SRC_DIR/rtk-install.sh"
  fi
  rtk gain >/dev/null 2>&1 || die "wrong 'rtk' on PATH (crates.io Rust Type Kit?). 'rtk gain' must work."
}

# ---------- graphify CLI ----------
install_graphify_cli() {
  log "installing graphify CLI ${GRAPHIFY_PY} (Python ${GRAPHIFY_PYREQ})"
  uv tool install --force --python "$GRAPHIFY_PYREQ" "graphifyy==${GRAPHIFY_PY}" >/dev/null
}

pick_python() { # a Python 3.8+ for agent-token-audit: distro first, else the uv one graphify uses
  local p
  for p in python3 python3.14 python3.13 python3.12 python3.11 python3.10 python3.9 python3.8; do
    have "$p" && "$p" -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null && { command -v "$p"; return 0; }
  done
  (cd "$HOME" && uv python find "$GRAPHIFY_PYREQ" 2>/dev/null)
}
