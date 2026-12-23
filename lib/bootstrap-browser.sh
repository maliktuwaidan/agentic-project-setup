#!/usr/bin/env bash
# bootstrap part: Chromium for Playwright e2e on every server (decision 40), required on glibc (decision 42):
# a failed download, missing libraries or a browser that does not start fail the install and verify.
# --no-chromium (saved) turns it off on a server with no web repos. The web pre-push hook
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

pw_dir_ok() { # a set PLAYWRIGHT_BROWSERS_PATH must be writable: a read-only one (an older Playwright's) fails the download
  [ -z "${PLAYWRIGHT_BROWSERS_PATH:-}" ] && return 0
  mkdir -p "$PLAYWRIGHT_BROWSERS_PATH" 2>/dev/null && [ -w "$PLAYWRIGHT_BROWSERS_PATH" ]
}

chromium_missing_libs() { # libraries the headless shell cannot find (empty: all there)
  local b; b="$(pw_shell_bin)"
  [ -n "$b" ] && have ldd || return 0
  { ldd "$b" 2>/dev/null || true; } | awk '/not found/ {print $1}' | sort -u | tr '\n' ' '
}

chromium_on() { # chromium_on [on|off]: saves a flag, else the saved choice; default on (decision 42)
  local f="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/chromium"
  if [ -n "${1:-}" ] && [ "$(cat "$f" 2>/dev/null || true)" != "$1" ]; then
    mkdir -p "$(dirname "$f")"; echo "$1" > "$f"; log "chromium: $1 (kept until changed)"
  fi
  [ "$(cat "$f" 2>/dev/null || echo on)" != off ]
}

chromium_starts() { # the headless shell renders a page (catches missing libraries ldd cannot see)
  local b; b="$(pw_shell_bin)"; [ -n "$b" ] || return 1
  local t=""; have timeout && t="timeout 60"
  # shellcheck disable=SC2086  # t is empty or one command with its argument
  $t "$b" --headless --no-sandbox --disable-gpu --disable-dev-shm-usage --dump-dom 'data:text/html,<p>ok</p>' 2>/dev/null \
    | grep -q '<p>ok</p>'
}

install_browsers() { # install_browsers <prereqs 0|1> [on|off]
  if is_musl; then warn "Playwright Chromium does not run on musl (Alpine): web repos run e2e in CI only here"; return 0; fi
  if ! chromium_on "${2:-}"; then warn "Chromium off (--no-chromium): web e2e before push and Playwright MCP do not work here"; return 0; fi
  local pkgs
  if [ "$1" = 1 ]; then
    [ "$(pkg_type)" != apt ] || as_root env DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null   # apt_t64 reads the lists
    pkgs="$(chromium_pkgs "$(pkg_type)")"
    # shellcheck disable=SC2086  # one package per word
    if [ -n "$pkgs" ]; then pkg_install $pkgs; else warn "no Chromium package list for $(pkg_type): install its libraries by hand"; fi
  fi
  pw_dir_ok || die "PLAYWRIGHT_BROWSERS_PATH=$PLAYWRIGHT_BROWSERS_PATH is not writable: unset it or point it at a writable folder, then rerun"
  log "Playwright $PLAYWRIGHT_V and Playwright MCP $PW_MCP_V Chromium (no-op when present)"
  local out; out="$(mktemp)"
  if ! npx -y "playwright@$PLAYWRIGHT_V" install chromium >"$out" 2>&1; then
    tail -n 5 "$out" >&2; rm -f "$out"
    die "Chromium download failed (needs cdn.playwright.dev or playwright.download.prss.microsoft.com); rerun, or --no-chromium on a server with no web repos"
  fi
  # Playwright MCP (web repos run it with --browser chromium) bundles its own Playwright: install its revision too
  if ! npx -y -p "@playwright/mcp@$PW_MCP_V" playwright install chromium >"$out" 2>&1; then
    tail -n 5 "$out" >&2; rm -f "$out"
    die "Chromium for Playwright MCP $PW_MCP_V failed to download; rerun, or --no-chromium on a server with no web repos"
  fi
  rm -f "$out"
  local miss; miss="$(chromium_missing_libs)"
  if [ -n "$miss" ] || ! chromium_starts; then
    if [ "$1" = 1 ]; then die "Chromium does not start after its packages were installed (missing: ${miss:-unknown}): install them by hand"; fi
    die "Chromium misses Linux libraries (${miss:-it does not start}): run ~/agent-stack/install.sh --install-prereqs in your own terminal (needs root)"
  fi
  log "Chromium starts"
}

chromium_ok() { # verify: the headless shell exists, finds all its libraries and renders a page
  pw_dir_ok && [ -n "$(pw_shell_bin)" ] && [ -z "$(chromium_missing_libs)" ] && chromium_starts
}

# agent-shot-guard (decision 62): a PreToolUse hook on browser_take_screenshot that refuses the shots that cost thousands of
# tokens: the full page, device pixels, or main, body or html as target. AGENT_SHOT_GUARD=0 turns it off.
# shellcheck disable=SC2016  # expanded by the hook's shell, not here
SHOT_HOOK_CMD='[ "${AGENT_SHOT_GUARD:-1}" = 0 ] || jq -c '\''(.tool_input // {}) as $i
  | if $i.fullPage == true or $i.scale == "device" or (($i.target // "") | tostring | test("^\\s*(main|body|html)\\s*$"; "i"))
    then {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason:
      "This picture costs up to 4,784 tokens. Take the part that changed (target), or the viewport (1,196). Layout: numbers from browser_evaluate. The owner wants the whole page as a file: page.screenshot({path, fullPage: true}) in browser_run_code_unsafe, then send the file, do not read it. AGENT_SHOT_GUARD=0 turns this off."}}
    else empty end'\'' 2>/dev/null || true'

add_shot_guard() { # add_shot_guard <settings.json>: runs after merge_settings; your own hooks stay
  local s="$1"
  jq --arg cmd "$SHOT_HOOK_CMD" '.hooks.PreToolUse = ((.hooks.PreToolUse // [])
      | map(select((.hooks // []) | map(.command // "") | any(contains("AGENT_SHOT_GUARD")) | not)))
    + [{"matcher":"mcp__.*__browser_take_screenshot","hooks":[{"type":"command","command":$cmd,"timeout":10}]}]' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
}

shot_guard_ok() { # verify: the hook is there once, refuses a full page and lets an element pass
  local cmd
  cmd="$(jq -r '[.hooks.PreToolUse[]?.hooks[]?.command // "" | select(contains("AGENT_SHOT_GUARD"))] | if length == 1 then .[0] else "" end' "$1")"
  [ -n "$cmd" ] || return 1
  grep -q '"deny"' <<<"$(echo '{"tool_input":{"fullPage":true}}' | AGENT_SHOT_GUARD=1 sh -c "$cmd")" \
    && [ -z "$(echo '{"tool_input":{"target":"e12"}}' | AGENT_SHOT_GUARD=1 sh -c "$cmd")" ]
}
