#!/bin/sh
# Distro smoke test: run inside a clean distro container, as root, with the kit clone mounted at /src.
# Installs the kit like a new server (install.sh piped to sh, --install-prereqs) and runs the checks.
#   docker run --rm -e AGENT_STACK_REF=<branch> -v "$PWD:/src:ro" <image> sh /src/tests/distro.sh
# AGENT_STACK_REF must be a branch in /src. Claude login, gh login and the deploy key are skipped.
# TEST_USER=sudo|doas: install that tool, then run as a normal user "agent" (password-less rule).
set -eu

if [ "$(id -u)" -eq 0 ]; then
  # Arch images ship without a synced package database; a real server has one.
  # openSUSE images enable non-OSS, codec and update repos; every package the kit installs comes from repo-oss
  # alone (checked 2026-12-16, Leap 15.6 and Tumbleweed). Each slow mirror hung 3 to 5 min, and Leap hit the
  # 30-min job limit, so CI keeps only repo-oss. A real server keeps its repos.
  case "$(. /etc/os-release && echo "$ID")" in
    arch*) pacman -Sy --noconfirm >/dev/null ;;
    opensuse*) zypper -q -n mr -a -d >/dev/null && zypper -q -n mr -e repo-oss ;;
  esac
  if [ -n "${TEST_USER:-}" ]; then
    # shellcheck source=../install.sh
    AGENT_STACK_LIB=1 . /src/install.sh
    pkg_install "$TEST_USER"
    if have useradd; then useradd -m -s /bin/sh agent; else adduser -D -s /bin/sh agent; fi
    case "$TEST_USER" in
      sudo) echo 'agent ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/agent ;;
      doas) mkdir -p /etc/doas.d && echo 'permit nopass agent' > /etc/doas.d/agent.conf ;;
    esac
    exec su -p agent -c 'HOME=/home/agent TEST_USER= sh /src/tests/distro.sh'
  fi
fi

export AGENT_STACK_REPO_URL=/src AGENT_STACK_REF="${AGENT_STACK_REF:-ci-test}"
export AGENT_STACK_REPORT=0   # CI never files failure reports; the job log is the report
cd "$HOME"
# /src has another owner; safe.directory is read from global config only
printf '[safe]\n\tdirectory = *\n' >> "$HOME/.gitconfig"

sh -s -- --install-prereqs --no-push-key </src/install.sh

# second run: update path, nothing to install, no root needed
"$HOME/agent-stack/install.sh" --no-push-key </dev/null

# unattended update path (what the auto-update timer runs): no terminal, saved args, result file
export PATH="$HOME/.local/bin:$PATH"
agent-stack-update --status | grep -qx 'auto-update: off' || { echo "[distro-test] auto-update should be off by default"; exit 1; }
mkdir -p "$HOME/.config/agent-stack" && echo --no-push-key > "$HOME/.config/agent-stack/update-args"
agent-stack-update --run --force || { tail -n 40 "$HOME/.local/state/agent-stack/update.log"; exit 1; }
grep -q ' ok ' "$HOME/.local/state/agent-stack/last-update"

# failure report summary with this distro's tools (busybox sed, cksum, readlink); never sent from CI
AGENT_STACK_REPORT=1 AGENT_STACK_LIB=1 sh -c '. "$HOME/agent-stack/install.sh"; report_save distro-test 1 "x $HOME/y" t "$HOME/agent-stack"' >/dev/null
r="$(ls "$HOME"/.local/state/agent-stack/reports/*.report)"
grep -qx 'msg=x ~/y' "$r" && grep -q '^kit=[0-9a-f]\{7,\} ' "$r" || { echo "[distro-test] failure report summary wrong"; cat "$r"; exit 1; }
rm -f "$r"
agent-stack-report status | grep -qx 'failure reports: off' || { echo "[distro-test] agent-stack-report status"; exit 1; }

# decision 56: the graphify reminders are the pinned CLI (no plugin, no uvx). The hook must run and exit 0 with no graph.
v="$(sed -n 's/^GRAPHIFY_PY="\([^"]*\)".*/\1/p' "$HOME/agent-stack/bootstrap.sh")"
"$HOME/.local/bin/graphify" --help >/dev/null && uv tool list | grep -qx "graphifyy v$v" || { echo "[distro-test] graphify CLI is not $v"; exit 1; }
echo '{"hook_event_name":"PreToolUse","tool_name":"Grep","tool_input":{"pattern":"x"}}' | (cd "$HOME" && "$HOME/.local/bin/graphify" hook-guard search) \
  || { echo "[distro-test] graphify hook-guard failed"; exit 1; }
# decision 40: Chromium for web e2e is on every glibc server, finds its libraries and starts
if ! ls /lib/ld-musl-* >/dev/null 2>&1; then
  b=""; for f in "$HOME"/.cache/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell "$HOME"/.cache/ms-playwright/chromium_headless_shell-*/*/headless_shell; do [ -f "$f" ] && b="$f"; done
  [ -n "$b" ] || { echo "[distro-test] Chromium not installed"; exit 1; }
  if command -v ldd >/dev/null 2>&1 && ldd "$b" | grep 'not found'; then echo "[distro-test] Chromium libraries missing"; exit 1; fi
  "$b" --headless --no-sandbox --disable-gpu --disable-dev-shm-usage --dump-dom 'data:text/html,<p>ok</p>' 2>/dev/null \
    | grep -q '<p>ok</p>' || { echo "[distro-test] Chromium does not start"; exit 1; }
fi
# decision 63: Pillow has a wheel for this libc and CPU, and the picture hook works
want='permission mode bypassPermissions, warning accepted'; [ "$(id -u)" != 0 ] || want='permission mode auto (.*as root'   # decision 67
"$HOME/agent-stack/bootstrap.sh" --verify 2>&1 | grep -q "PASS.*$want" || { echo "[distro-test] permission mode is not: $want"; exit 1; }
"$HOME/agent-stack/bootstrap.sh" --verify 2>&1 | grep -q 'PASS.*agent-image-fit' || { echo "[distro-test] agent-image-fit does not work"; exit 1; }
# real root only (not the sudo and doas rows): unpack_verified does not restore an archive's owners; prints PASS or SKIP
[ "$(id -u)" != 0 ] || bash "$HOME/agent-stack/tests/private-download-test.sh" "$HOME/agent-stack" root-unpack || exit 1
echo "[distro-test] PASS $(. /etc/os-release && echo "$PRETTY_NAME") $(uname -m) user=$(id -un)"
