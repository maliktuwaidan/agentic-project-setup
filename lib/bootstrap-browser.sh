#!/usr/bin/env bash
# bootstrap part: Chromium for Playwright e2e on every server (decision 40). The web pre-push hook
# (agent-project-init) runs e2e here, so CI does not reinstall a browser on every pull request.
# Linux packages need root: only with --install-prereqs (update runs never use sudo). The browser
# goes to ~/.cache/ms-playwright (user space), once per Playwright version; repos on another version
# download theirs on their first pre-push. Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh

apt_t64() { # Ubuntu 24.04+ and Debian 13 renamed some libraries to <name>t64; plain names are virtual there
  local p out=""
  for p in "$@"; do
    if have apt-cache && [ -n "$(apt-cache show --no-all-versions "${p}t64" 2>/dev/null | head -n 1)" ]; then out="$out ${p}t64"; else out="$out $p"; fi
  done
  echo "${out# }"
}

chromium_pkgs() { # chromium_pkgs <pkg type>: Linux packages Chromium (headless shell) loads, plus one font family
  case "$1" in
    apt) apt_t64 libnss3 libnspr4 libatk1.0-0 libatk-bridge2.0-0 libatspi2.0-0 libcups2 libdbus-1-3 libdrm2 libgbm1 libglib2.0-0 libpango-1.0-0 libcairo2 libasound2 libx11-6 libxcb1 libxcomposite1 libxdamage1 libxext6 libxfixes3 libxkbcommon0 libxrandr2 fonts-liberation ;;
    dnf|yum) echo "nss nspr atk at-spi2-atk at-spi2-core cups-libs dbus-libs libdrm mesa-libgbm glib2 pango cairo alsa-lib libX11 libxcb libXcomposite libXdamage libXext libXfixes libxkbcommon libXrandr dejavu-sans-fonts" ;;
    zypper) echo "mozilla-nss mozilla-nspr libatk-1_0-0 libatk-bridge-2_0-0 libatspi0 libcups2 libdbus-1-3 libdrm2 libgbm1 libglib-2_0-0 libpango-1_0-0 libcairo2 libasound2 libX11-6 libxcb1 libXcomposite1 libXdamage1 libXext6 libXfixes3 libxkbcommon0 libXrandr2 dejavu-fonts" ;;
    pacman) echo "nss nspr at-spi2-core libcups dbus libdrm mesa glib2 pango cairo alsa-lib libx11 libxcb libxcomposite libxdamage libxext libxfixes libxkbcommon libxrandr ttf-dejavu" ;;
  esac
}

pw_shell_bin() { # the newest Playwright headless shell binary on this server, if any (no find: minimal images lack it)
  local d="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}" b last=""
  for b in "$d"/chromium_headless_shell-*/*/chrome-headless-shell "$d"/chromium_headless_shell-*/*/headless_shell; do
    [ -f "$b" ] && last="$b"
  done
  echo "$last"
}

chromium_missing_libs() { # libraries the headless shell cannot find (empty: all there)
  local b; b="$(pw_shell_bin)"
  [ -n "$b" ] && have ldd || return 0
  { ldd "$b" 2>/dev/null || true; } | awk '/not found/ {print $1}' | sort -u | tr '\n' ' '
}

install_browsers() { # install_browsers <prereqs 0|1>
  if is_musl; then warn "Playwright Chromium does not run on musl (Alpine): web repos run e2e in CI only here"; return 0; fi
  local pkgs
  if [ "$1" = 1 ]; then
    [ "$(pkg_type)" != apt ] || as_root env DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null   # apt_t64 reads the lists
    pkgs="$(chromium_pkgs "$(pkg_type)")"
    # shellcheck disable=SC2086  # one package per word
    if [ -n "$pkgs" ]; then pkg_install $pkgs; else warn "no Chromium package list for $(pkg_type): install its libraries by hand"; fi
  fi
  log "Playwright $PLAYWRIGHT_V and Playwright MCP $PW_MCP_V Chromium (no-op when present)"
  local out; out="$(mktemp)"
  if ! npx -y "playwright@$PLAYWRIGHT_V" install chromium >"$out" 2>&1; then
    tail -n 5 "$out" >&2; rm -f "$out"
    warn "Chromium download failed: web pre-push e2e downloads it on first use"; return 0
  fi
  # Playwright MCP (web repos run it with --browser chromium) bundles its own Playwright: install its revision too
  if ! npx -y -p "@playwright/mcp@$PW_MCP_V" playwright install chromium >"$out" 2>&1; then
    tail -n 5 "$out" >&2; warn "Chromium for Playwright MCP $PW_MCP_V failed: run npx -y -p @playwright/mcp@$PW_MCP_V playwright install chromium"
  fi
  rm -f "$out"
  local miss; miss="$(chromium_missing_libs)"
  [ -z "$miss" ] || warn "Chromium misses Linux libraries ($miss): rerun install.sh --install-prereqs"
}

chromium_ok() { # verify: the headless shell exists and finds all its libraries
  [ -n "$(pw_shell_bin)" ] && [ -z "$(chromium_missing_libs)" ]
}
