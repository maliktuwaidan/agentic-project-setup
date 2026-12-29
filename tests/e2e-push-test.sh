#!/usr/bin/env bash
# Usage: tests/e2e-push-test.sh <kit dir>
# Decision 40: web repos run e2e before push (scripts/e2e-push.sh, only when the push has web files);
# CI e2e runs every 3 days; the server keeps Chromium (bootstrap-browser.sh). Temp repos, temp HOME, stub npx.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/bin"
export HOME="$T/home" AGENT_TEMPLATE="$KIT/project-template"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }

# pins and package lists
pw_init="$(sed -n 's/^PLAYWRIGHT_V="\([^"]*\)".*/\1/p' "$KIT/project-init.sh")"
pw_boot="$(sed -n 's/^PLAYWRIGHT_V="\([^"]*\)".*/\1/p' "$KIT/bootstrap.sh")"
[ -n "$pw_boot" ] && [ "$pw_boot" = "$pw_init" ] && ok "PLAYWRIGHT_V same in bootstrap and project-init ($pw_boot)" || no "PLAYWRIGHT_V differs: $pw_boot vs $pw_init"
have() { command -v "$1" >/dev/null 2>&1; }   # from bootstrap.sh
mcp_init="$(sed -n 's/.*PW_MCP_V="\([^"]*\)".*/\1/p' "$KIT/project-init.sh")"
mcp_boot="$(sed -n 's/^PW_MCP_V="\([^"]*\)".*/\1/p' "$KIT/bootstrap.sh")"
[ -n "$mcp_boot" ] && [ "$mcp_boot" = "$mcp_init" ] && ok "PW_MCP_V same in bootstrap and project-init ($mcp_boot)" || no "PW_MCP_V differs: $mcp_boot vs $mcp_init"
# shellcheck source=../lib/bootstrap-browser.sh
. "$KIT/lib/bootstrap-browser.sh"
for t in apt dnf yum zypper pacman; do [ -n "$(chromium_pkgs "$t")" ] && ok "Chromium packages for $t" || no "no Chromium packages for $t"; done
# a read-only PLAYWRIGHT_BROWSERS_PATH (an older Playwright's folder) fails install and verify by name
( unset PLAYWRIGHT_BROWSERS_PATH; pw_dir_ok ) && ok "browser folder: default is fine" || no "default browser folder refused"
for d in pw-ro pw-rw; do   # a stand-in headless shell that renders the test page
  mkdir -p "$T/$d/chromium_headless_shell-1/chrome-linux"
  printf '#!/bin/sh\necho "<p>ok</p>"\n' > "$T/$d/chromium_headless_shell-1/chrome-linux/chrome-headless-shell"
  chmod 755 "$T/$d/chromium_headless_shell-1/chrome-linux/chrome-headless-shell"
done
chmod 555 "$T/pw-ro"
PLAYWRIGHT_BROWSERS_PATH="$T/pw-rw/new" pw_dir_ok && ok "browser folder: writable is fine" || no "writable browser folder refused"
PLAYWRIGHT_BROWSERS_PATH="$T/pw-rw" chromium_ok && ok "verify passes on a writable folder with a browser" || no "verify on a writable folder"
if [ "$(id -u)" != 0 ]; then   # root writes anywhere
  PLAYWRIGHT_BROWSERS_PATH="$T/pw-ro" pw_dir_ok && no "read-only PLAYWRIGHT_BROWSERS_PATH passed" || ok "read-only PLAYWRIGHT_BROWSERS_PATH refused"
  PLAYWRIGHT_BROWSERS_PATH="$T/pw-ro" chromium_ok && no "verify passed on a read-only browser folder" || ok "verify fails on a read-only browser folder"
fi
chmod 755 "$T/pw-ro"

# generated files
mkdir -p "$T/remote" && git init -q --bare "$T/remote/r.git"
git init -q -b main "$T/repo"; R="$T/repo"; git -C "$R" remote add origin "$T/remote/r.git"
mkdir -p "$R/web" && echo '{"name":"w","dependencies":{"react":"19"}}' > "$R/web/package.json"
(cd "$R" && bash "$KIT/project-init.sh" --yes > "$T/out" 2>&1) || no "agent-project-init exit"
grep -q 'run: sh scripts/e2e-push.sh' "$R/lefthook.yml" && ok "lefthook pre-push e2e" || no "lefthook pre-push e2e"
jq -e '.mcpServers.playwright.args | index("--browser") as $i | $i != null and .[$i + 1] == "chromium"' "$R/.mcp.json" >/dev/null \
  && ok "Playwright MCP uses --browser chromium" || no "MCP browser arg"
grep -q '.mcp.json' "$T/out" && ok "new .mcp.json recorded in the report" || no ".mcp.json not in the report"
grep -q "if: github.event_name == 'schedule' || github.event_name == 'workflow_dispatch'" "$R/.github/workflows/ci.yml" \
  && grep -q 'cron: "41 3 \*/3 \* \*"' "$R/.github/workflows/ci.yml" && ok "CI e2e every 3 days only" || no "CI e2e trigger"

# the push filter (run the script as lefthook would, from the repo root)
printf '#!/bin/sh\n[ "$2" = test ] && { echo E2E-RAN; exit "${E2E_RC:-0}"; }\nexit 0\n' > "$T/bin/npx"; chmod +x "$T/bin/npx"
mkdir -p "$R/web/node_modules/@playwright/test"; echo node_modules >> "$R/.gitignore"
# LEFTHOOK=0: where lefthook is installed, agent-project-init wired the temp repo's hooks, and this test's own push
# would run the pre-push e2e with the real npx (no @playwright/test here), be refused and leave no origin/main.
g() { LEFTHOOK=0 git -C "$R" "$@"; }
run() { (cd "$R" && PATH="$T/bin:$PATH" sh scripts/e2e-push.sh 2>&1; true); }
g add -A >/dev/null; g commit -qm "chore: init"; g push -q -u origin main 2>/dev/null || no "setup: push of main refused (a git hook in the temp repo?)"
g remote set-head origin main >/dev/null 2>&1
change() { mkdir -p "$R/$(dirname "$1")"; echo "/*$RANDOM*/" >> "$R/$1"; g add -A; g commit -qm "feat: x"; }
g switch -qc b1; change README.md;          grep -q 'skipped' <<<"$(run)" && ok "new branch, docs only: skipped" || no "docs only"
g switch -q main; g switch -qc b2; change src/a.ts; grep -q 'skipped' <<<"$(run)" && ok "new branch, backend only: skipped" || no "backend only"
g switch -q main; g switch -qc b3; change web/src/x/a.ts; grep -q E2E-RAN <<<"$(run)" && ok "new branch, web file: runs" || no "web file"
g push -q -u origin b3 2>/dev/null; change NOTES.md; grep -q skipped <<<"$(run)" && ok "pushed branch, docs since last push: skipped" || no "pushed branch docs"
change web/b.css; grep -q E2E-RAN <<<"$(run)" && ok "pushed branch, web since last push: runs" || no "pushed branch web"
rm -f "$R/.git/e2e-pass"
(cd "$R" && PATH="$T/bin:$PATH" E2E_RC=1 sh scripts/e2e-push.sh >/dev/null 2>&1) && no "failing e2e must block" || ok "failing e2e blocks the push"
# decision 61: the same files are not tested twice; a failure, an uncommitted file or BASE_URL never counts as passed
again() { grep -q 'already passed here' <<<"$(run)"; }
run >/dev/null; again && ok "same files after a pass: skipped" || no "same files tested twice"
echo x > "$R/web/new.css"; again && no "uncommitted file: skipped" || ok "uncommitted file: runs"; rm "$R/web/new.css"
grep -q E2E-RAN <<<"$(cd "$R" && PATH="$T/bin:$PATH" BASE_URL=http://x sh scripts/e2e-push.sh 2>&1)" && ok "BASE_URL: runs" || no "BASE_URL skipped"
echo ".env" >> "$R/.gitignore"; g commit -qam "chore: ignore"; run >/dev/null; again || no "setup: clean pass"
echo "API=2" > "$R/web/.env"; again && no "changed .env: skipped" || ok "changed .env (ignored by git): runs"; rm "$R/web/.env"
change web/c.css; (cd "$R" && PATH="$T/bin:$PATH" E2E_RC=1 sh scripts/e2e-push.sh >/dev/null 2>&1)
again && no "a failed run counted as passed" || ok "after a failed run: runs again"
change web/d.css; rm -rf "$R/web/node_modules"; grep -q "npm ci" <<<"$(cd "$R" && PATH="$T/bin:$PATH" sh scripts/e2e-push.sh 2>&1)" && ok "missing node_modules: tells to run npm ci" || no "missing node_modules"

# older .mcp.json from the kit (Google Chrome default) gets the browser arg; an owner entry stays
jq '.mcpServers.playwright.args |= map(select(. != "--browser" and . != "chromium" and . != "--idle-timeout" and . != "300000"))' "$R/.mcp.json" > "$T/m.json" && cp "$T/m.json" "$R/.mcp.json"
(cd "$R" && bash "$KIT/project-init.sh" --yes > "$T/out3" 2>&1)
jq -e '.mcpServers.playwright.args | index("chromium") != null' "$R/.mcp.json" >/dev/null && ok "kit MCP entry from #50 upgraded" || no "old MCP entry"
jq '.mcpServers.playwright.args += ["--viewport-size","800x600"] | .mcpServers.playwright.args |= map(select(. != "--browser" and . != "chromium"))' "$R/.mcp.json" > "$T/m.json" && cp "$T/m.json" "$R/.mcp.json"
(cd "$R" && bash "$KIT/project-init.sh" --yes > "$T/out4" 2>&1)
jq -e '.mcpServers.playwright.args | index("--viewport-size") != null' "$R/.mcp.json" >/dev/null && ok "owner-changed MCP entry kept" || no "owner MCP entry"

# decision 61: unchanged files of an earlier kit are renewed, edited ones stay
jq '.mcpServers.playwright.args = ["-y","@playwright/mcp@0.0.87","--headless","--isolated","--image-responses","allow","--console-level","error","--codegen","none","--no-webmcp","--browser","chromium"]' "$R/.mcp.json" > "$T/m.json" && cp "$T/m.json" "$R/.mcp.json"
# back to the old text, by the change of decision 61 in reverse
python3 - "$R" <<'PY'
import re,sys,pathlib
R=pathlib.Path(sys.argv[1])
def sub(f,pairs):
    s=(R/f).read_text()
    for a,b in pairs:
        s,n=re.subn(a,lambda m:b,s,flags=re.S); assert n==1,(f,a)
    (R/f).write_text(s)
sub("scripts/e2e-push.sh",[(r"# Files that already passed here.*?skipped\"; exit 0; fi\ncd","cd"),(r'\n\[ -z "\$tree" \][^\n]*',"")])
sub("web/playwright.config.ts",[(r"  // An agent reads.*?baseURL, contextOptions.*?\},\n","  reporter: process.env.CI ? 'github' : 'list',\n  use: { baseURL },\n")])
sub("web/tests/e2e/smoke.spec.ts",[(r"  // Rule, count.*?`\);\n","  const serious = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');\n")])
PY
echo "// mine" >> "$R/.claude/rules/browser.md"
(cd "$R" && bash "$KIT/project-init.sh" --yes > "$T/out5" 2>&1)
jq -e '.mcpServers.playwright.args as $a | $a[($a | index("--idle-timeout")) + 1] == "300000"' "$R/.mcp.json" >/dev/null && ok "kit MCP entry gets --idle-timeout" || no "MCP idle timeout"
grep -q e2e-pass "$R/scripts/e2e-push.sh" && ok "old e2e-push.sh renewed" || no "old e2e-push.sh not renewed"
grep -q "'dot'" "$R/web/playwright.config.ts" && grep -q 'slice(0, 3)' "$R/web/tests/e2e/smoke.spec.ts" && ok "old config and smoke test renewed" || no "old config or smoke test not renewed"
grep -q '^// mine' "$R/.claude/rules/browser.md" && ok "edited browser.md stays" || no "edited browser.md replaced"
echo "// mine" >> "$R/web/playwright.config.ts"; (cd "$R" && bash "$KIT/project-init.sh" --yes >/dev/null 2>&1)
grep -q '^// mine' "$R/web/playwright.config.ts" && ok "edited config stays" || no "edited config replaced"

# older web repo: owner steps
printf 'pre-commit:\n  commands: {}\n' > "$R/lefthook.yml"
printf 'jobs:\n  e2e:\n    runs-on: x\n' > "$R/.github/workflows/ci.yml"
(cd "$R" && bash "$KIT/project-init.sh" --yes > "$T/out2" 2>&1)
grep -q 'run: sh scripts/e2e-push.sh' "$T/out2" && grep -q 'ci.yml: give the e2e job' "$T/out2" && ok "older web repo: owner steps" || no "older web repo steps"

# decision 42: Chromium is required on glibc; --no-chromium is saved; a failed download or a browser that
# does not start fails the install (stub npx; each case in a subshell because die exits)
mkdir -p "$T/h42/bin"
printf '#!/bin/sh\nexit "${NPX_RC:-0}"\n' > "$T/h42/bin/npx"; chmod +x "$T/h42/bin/npx"
case42() { # case42 <name> <expected rc> <prereqs> <flag> [env...]: runs install_browsers with a fake browser folder
  local name="$1" exp="$2" pre="$3" flag="$4"; shift 4
  # shellcheck disable=SC2163  # "$@" holds NAME=value pairs
  ( export HOME="$T/h42/home" XDG_CONFIG_HOME="$T/h42/home/.config" PATH="$T/h42/bin:$PATH" PLAYWRIGHT_BROWSERS_PATH="$T/h42/pw" "$@"
    # shellcheck disable=SC1091
    source "$KIT/bootstrap.sh" >/dev/null 2>&1; set +eE; trap - ERR EXIT
    is_musl() { return 1; }
    install_browsers "$pre" "$flag" >/dev/null 2>&1 ); local rc=$?
  { [ "$exp" = 0 ] && [ "$rc" = 0 ]; } || { [ "$exp" = 1 ] && [ "$rc" != 0 ]; } && ok "chromium: $name" || no "chromium: $name (rc $rc)"
}
mkdir -p "$T/h42/pw/chromium_headless_shell-1/chrome-linux"; B="$T/h42/pw/chromium_headless_shell-1/chrome-linux/headless_shell"
printf '#!/bin/sh\necho "<html><body><p>ok</p></body></html>"\n' > "$B"; chmod +x "$B"
case42 "browser starts: pass" 0 0 ""
case42 "download fails: install fails" 1 0 "" NPX_RC=1
printf '#!/bin/sh\nexit 1\n' > "$B"
case42 "browser does not start: install fails" 1 0 ""
case42 "--no-chromium: skipped" 0 0 off
[ "$(cat "$T/h42/home/.config/agent-stack/chromium")" = off ] && ok "chromium: --no-chromium saved" || no "chromium: choice not saved"
case42 "saved off: still skipped" 0 0 ""
case42 "--chromium: required again" 1 0 on

exit "$fails"
