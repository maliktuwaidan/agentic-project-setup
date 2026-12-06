#!/usr/bin/env bash
# agent-project-init v2: add only the components a repo needs.
#
# Usage (run at the repo root):
#   agent-project-init                 detect, show the plan, ask, then write
#   agent-project-init --yes           no question (for agents, after the user agreed)
#   agent-project-init --dry-run       show the plan only
#   agent-project-init --with fastlane,context7 --without web
#
# Components:
#   auto-detected: web, api, mobile, container, brands
#   opt-in only:   fastlane, mobsf, context7
#
# Safe to run again: it never overwrites a file. It only adds what is missing.
set -euo pipefail

INIT_VERSION=2
TEMPLATE="${AGENT_TEMPLATE:-$HOME/.claude/templates/product-brand-project}"

# ---------- pins (reviewed 2026-12-05) ----------
ACT_CHECKOUT="actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1"
ACT_SETUP_NODE="actions/setup-node@8fccf151e3ba8038c300f83b40c8fd1e94f9c5ce # v7.2.0"
ACT_RELEASE="googleapis/release-please-action@45996ed1f6d02564a971a2fa1b5860e934307cf7 # v5.0.0"
GITLEAKS_V="8.30.1";  GITLEAKS_SHA="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
OSV_V="2.7.1";        OSV_SHA="fb7dab19a8bd9bbe5c3189f09d4b7ee1820c9553a23bac202648a56efd2f6ee8"
OPENGREP_V="1.33.1";  OPENGREP_SHA="46e8133cc490f9f50518061590ce2f6be5a08afaeda034471c0ceda4b3899808"
ZIZMOR_V="1.33.1"
SCHEMATHESIS_V="4.35.0"
PLAYWRIGHT_V="1.65.2"; AXE_V="4.14.1"; PW_MCP_V="0.0.86"
CONTEXT7_V="4.9.4"
SD_V="5.8.0"
FASTLANE_V="2.242.0"
MOBSF_V="v4.6.9"

ALL=(web api mobile container brands fastlane mobsf context7)
OPT_IN=(fastlane mobsf context7)

YES=0; DRY=0; WITH=""; WITHOUT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) YES=1 ;;
    --dry-run) DRY=1 ;;
    --with) WITH="${2:-}"; shift ;;
    --without) WITHOUT="${2:-}"; shift ;;
    -h|--help) sed -n 2,15p "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

log()  { printf '\033[1;34m[init]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
have jq || { echo "jq is required" >&2; exit 1; }

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

# ---------- detection ----------
declare -A ON WHY
for c in "${ALL[@]}"; do ON[$c]=0; WHY[$c]=""; done
WEB_DIR=""; OPENAPI=""; DOCKERFILE=""; BACKEND=""; BRANDS=()

pkg_files() { find . -maxdepth 3 -name package.json -not -path '*/node_modules/*' 2>/dev/null | sort; }
pkg_has() { # pkg_has <file> <dep>...
  local f="$1"; shift
  local d; for d in "$@"; do
    jq -e --arg d "$d" '((.dependencies // {}) + (.devDependencies // {})) | has($d)' "$f" >/dev/null 2>&1 && return 0
  done
  return 1
}

WEB_DEPS=(react next vue nuxt svelte @sveltejs/kit astro @angular/core vite solid-js @remix-run/react preact lit)
MOBILE_DEPS=(react-native expo)
BACKEND_DEPS=(express fastify @nestjs/core hono koa @hapi/hapi)

while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -z "$WEB_DIR" ] && pkg_has "$f" "${WEB_DEPS[@]}" && ! pkg_has "$f" "${MOBILE_DEPS[@]}"; then
    WEB_DIR="$(dirname "$f")"; ON[web]=1; WHY[web]="web framework in $f"
  fi
  if pkg_has "$f" "${MOBILE_DEPS[@]}"; then ON[mobile]=1; WHY[mobile]="react-native/expo in $f"; fi
  if pkg_has "$f" "${BACKEND_DEPS[@]}"; then BACKEND="node server in $f"; fi
done < <(pkg_files)

if [ "${ON[web]}" = 0 ]; then
  for p in index.html public/index.html src/index.html; do
    [ -f "$p" ] && { ON[web]=1; WEB_DIR="."; WHY[web]="$p"; break; }
  done
fi
[ -f pubspec.yaml ] && { ON[mobile]=1; WHY[mobile]="pubspec.yaml (Flutter)"; }
compgen -G "android/build.gradle*" >/dev/null && { ON[mobile]=1; WHY[mobile]="android/ project"; }
compgen -G "android/app/build.gradle*" >/dev/null && { ON[mobile]=1; WHY[mobile]="android/ project"; }
compgen -G "ios/*.xcodeproj" >/dev/null && { ON[mobile]=1; WHY[mobile]="ios/ project"; }
[ -f ios/Podfile ] && { ON[mobile]=1; WHY[mobile]="ios/Podfile"; }

OPENAPI="$(find . -maxdepth 4 -not -path '*/node_modules/*' -not -path './.git/*' \
  \( -iname 'openapi*.yaml' -o -iname 'openapi*.yml' -o -iname 'openapi*.json' \
     -o -iname 'swagger*.yaml' -o -iname 'swagger*.yml' -o -iname 'swagger*.json' \) 2>/dev/null | sort | head -1)"
OPENAPI="${OPENAPI#./}"
[ -n "$OPENAPI" ] && { ON[api]=1; WHY[api]="$OPENAPI"; }
[ -f go.mod ] && BACKEND="${BACKEND:-go.mod}"
grep -qiE 'fastapi|django|flask' pyproject.toml requirements*.txt 2>/dev/null && BACKEND="${BACKEND:-python web framework}"
[ -f pom.xml ] && BACKEND="${BACKEND:-pom.xml}"

DOCKERFILE="$(find . -maxdepth 3 -not -path '*/node_modules/*' -not -path './.git/*' \
  \( -name Dockerfile -o -name 'Dockerfile.*' -o -name Containerfile \) 2>/dev/null | sort | head -1)"
DOCKERFILE="${DOCKERFILE#./}"
[ -n "$DOCKERFILE" ] && { ON[container]=1; WHY[container]="$DOCKERFILE"; }

for d in brands/*/; do
  [ -d "$d" ] || continue
  b="$(basename "$d")"; [ "$b" = "_template" ] && continue
  BRANDS+=("$b")
done
[ ${#BRANDS[@]} -gt 0 ] && { ON[brands]=1; WHY[brands]="brands: ${BRANDS[*]}"; }

# ---------- overrides ----------
in_list() { local x="$1" l="$2"; [[ ",$l," == *",$x,"* ]]; }
# Components forced earlier with --with stay on, unless --without turns them off now.
if [ -f .agent-stack.json ]; then
  PREV_FORCED="$(jq -r '(.forced // []) | join(",")' .agent-stack.json 2>/dev/null || true)"
  for c in $(echo "$PREV_FORCED" | tr ',' ' '); do
    in_list "$c" "$WITHOUT" || in_list "$c" "$WITH" || WITH="${WITH:+$WITH,}$c"
  done
fi
for c in "${ALL[@]}"; do
  if in_list "$c" "$WITH"; then ON[$c]=1; WHY[$c]="${WHY[$c]:-forced by --with (kept in .agent-stack.json)}"; fi
  if in_list "$c" "$WITHOUT"; then ON[$c]=0; WHY[$c]="off by --without"; fi
done
for c in $(echo "$WITH,$WITHOUT" | tr ',' ' '); do
  [[ " ${ALL[*]} " == *" $c "* ]] || { echo "unknown component: $c" >&2; exit 2; }
done
if [ "${ON[fastlane]}" = 1 ] && [ "${ON[mobile]}" = 0 ]; then warn "fastlane needs mobile; turning it off"; ON[fastlane]=0; WHY[fastlane]="off: needs mobile"; fi
if [ "${ON[mobsf]}" = 1 ] && [ "${ON[mobile]}" = 0 ]; then warn "mobsf needs mobile; turning it off"; ON[mobsf]=0; WHY[mobsf]="off: needs mobile"; fi
[ "${ON[web]}" = 1 ] && [ -z "$WEB_DIR" ] && WEB_DIR="."

# ---------- release type ----------
RELEASE_TYPE=simple
if   [ -f package.json ] && [ "$(pkg_files | wc -l)" -eq 1 ]; then RELEASE_TYPE=node
elif [ -f pyproject.toml ]; then RELEASE_TYPE=python
elif [ -f go.mod ]; then RELEASE_TYPE=go
elif [ -f Cargo.toml ]; then RELEASE_TYPE=rust
fi
DEFAULT_BRANCH="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||' || true)"
DEFAULT_BRANCH="${DEFAULT_BRANCH:-main}"

# ---------- plan ----------
echo
echo "Repo: $ROOT  (default branch: $DEFAULT_BRANCH, release type: $RELEASE_TYPE)"
printf '%-10s %-4s %s\n' COMPONENT ON REASON
for c in "${ALL[@]}"; do
  tag=""; [[ " ${OPT_IN[*]} " == *" $c "* ]] && tag=" (opt-in)"
  printf '%-10s %-4s %s\n' "$c" "$([ "${ON[$c]}" = 1 ] && echo yes || echo no)" "${WHY[$c]:-not found}$tag"
done
[ -n "$BACKEND" ] && [ "${ON[api]}" = 0 ] && warn "backend found ($BACKEND) but no OpenAPI file: add one to turn on 'api' (contract tests)."
echo
[ "$DRY" = 1 ] && exit 0
if [ "$YES" != 1 ]; then
  if [ -t 0 ]; then read -r -p "Write these files? [y/N] " a; [[ "$a" =~ ^[Yy] ]] || exit 0
  else echo "No terminal: re-run with --yes after you agree with the plan." >&2; exit 1; fi
fi

# ---------- writers ----------
WROTE=(); SKIPPED=(); OWNER_TODO=()
put() { # put <path>  (content on stdin), never overwrite
  local p="$1"
  if [ -e "$p" ]; then SKIPPED+=("$p"); cat >/dev/null; return 0; fi
  mkdir -p "$(dirname "$p")"; cat > "$p"; WROTE+=("$p")
}
ignore_line() { # add a .gitignore line once
  touch .gitignore
  grep -qxF -- "$1" .gitignore || { echo "$1" >> .gitignore; WROTE+=(".gitignore: $1"); }
}

# ---------- core docs (template) ----------
if [ -d "$TEMPLATE" ]; then
  while IFS= read -r -d '' f; do
    rel="${f#"$TEMPLATE"/}"
    [ "$rel" = "PROJECT-SETUP.md" ] && continue
    put "$rel" < "$f"
  done < <(find "$TEMPLATE" -type f -print0 | sort -z)
else
  warn "template not found at $TEMPLATE (run bootstrap.sh first). Skipping docs."
fi

# ---------- .gitignore ----------
for l in graphify-out/ .worktrees .env '.env.*' '!.env.example' .claude/settings.local.json; do ignore_line "$l"; done
if [ "${ON[web]}" = 1 ]; then for l in playwright-report/ test-results/ .playwright-mcp/; do ignore_line "$l"; done; fi

# ---------- git hooks (always: secrets + commit message) ----------
put scripts/check-commit-msg.sh <<'EOF'
#!/bin/sh
# Conventional Commits check, used by lefthook commit-msg. Generated by agent-project-init.
first=$(head -n1 "$1")
case "$first" in
  Merge\ *|Revert\ *|fixup!\ *|squash!\ *|amend!\ *) exit 0 ;;
esac
if printf '%s\n' "$first" | grep -Eq '^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([A-Za-z0-9._/-]+\))?!?: .+'; then
  exit 0
fi
echo "commit-msg: use Conventional Commits, e.g. 'feat(api): add login'. Got: $first" >&2
exit 1
EOF
chmod +x scripts/check-commit-msg.sh 2>/dev/null || true

put lefthook.yml <<'EOF'
# Generated by agent-project-init v2. Local hooks stay small on purpose:
# secrets must never reach history, and release-please needs Conventional Commits.
# Everything else (SAST, dependency advisories, workflow audit) runs in CI.
# Output is quiet on success (saves agent tokens) and full on failure.
output:
  - failure
  - execution_out
pre-commit:
  commands:
    secrets:
      run: gitleaks git --pre-commit --staged --redact --no-banner --log-level warn -v
commit-msg:
  commands:
    conventional:
      run: sh scripts/check-commit-msg.sh {1}
EOF

# ---------- CI ----------
CI_JOBS=""
add_job() { CI_JOBS+="$1"$'\n'; }

add_job "  secrets:
    name: Secrets (gitleaks)
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          fetch-depth: 0
          persist-credentials: false
      - name: Install gitleaks $GITLEAKS_V (sha256 pinned)
        run: |
          curl -sSfL -o /tmp/gl.tgz https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_V/gitleaks_${GITLEAKS_V}_linux_x64.tar.gz
          echo \"$GITLEAKS_SHA  /tmp/gl.tgz\" | sha256sum -c -
          tar -xzf /tmp/gl.tgz -C /tmp gitleaks
      - name: Scan history
        run: /tmp/gitleaks git --redact --no-banner -v
"
add_job "  sast:
    name: SAST (opengrep)
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - name: Install opengrep $OPENGREP_V (sha256 pinned)
        run: |
          curl -sSfL -o /tmp/opengrep https://github.com/opengrep/opengrep/releases/download/v$OPENGREP_V/opengrep_manylinux_x86
          echo \"$OPENGREP_SHA  /tmp/opengrep\" | sha256sum -c -
          chmod +x /tmp/opengrep
      - name: Scan
        run: |
          cfg=(--config p/default)
          if compgen -G \".opengrep/rules/*.y*ml\" >/dev/null; then cfg+=(--config .opengrep/rules); fi
          /tmp/opengrep scan \"\${cfg[@]}\" --error .
"
add_job "  deps:
    name: Dependency advisories (osv-scanner)
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - name: Install osv-scanner $OSV_V (sha256 pinned)
        run: |
          curl -sSfL -o /tmp/osv-scanner https://github.com/google/osv-scanner/releases/download/v$OSV_V/osv-scanner_linux_amd64
          echo \"$OSV_SHA  /tmp/osv-scanner\" | sha256sum -c -
          chmod +x /tmp/osv-scanner
      - name: Scan lockfiles
        run: |
          set +e; /tmp/osv-scanner scan source -r .; rc=\$?; set -e
          if [ \"\$rc\" -eq 128 ]; then echo \"No lockfiles found: nothing to scan.\"; exit 0; fi
          exit \"\$rc\"
"
add_job "  workflows:
    name: Workflow audit (zizmor)
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - name: Audit workflows with zizmor $ZIZMOR_V
        env:
          GH_TOKEN: \${{ github.token }}
        run: pipx run zizmor==$ZIZMOR_V .github/workflows
"
if [ "${ON[web]}" = 1 ]; then
add_job "  e2e:
    name: Web e2e and accessibility (Playwright, axe)
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: $WEB_DIR
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - uses: $ACT_SETUP_NODE
        with:
          node-version: 22
      - name: Playwright + axe (skips until playwright.config exists)
        env:
          BASE_URL: \${{ vars.E2E_BASE_URL }}
        run: |
          if ! compgen -G \"playwright.config.*\" >/dev/null; then echo \"No playwright.config: skipping.\"; exit 0; fi
          npm ci
          npx playwright install --with-deps chromium
          npx playwright test
"
fi
if [ "${ON[brands]}" = 1 ]; then
add_job "  tokens:
    name: Brand tokens (Style Dictionary)
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - uses: $ACT_SETUP_NODE
        with:
          node-version: 22
      - name: Build brand tokens and check the committed output is fresh
        run: |
          sh scripts/build-tokens.sh
          git diff --exit-code -- brands/ || { echo \"Token build output is stale: run 'sh scripts/build-tokens.sh' and commit.\"; exit 1; }
"
fi
if [ "${ON[container]}" = 1 ]; then
add_job "  image:
    name: Container image (osv-scanner)
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - name: Install osv-scanner $OSV_V (sha256 pinned)
        run: |
          curl -sSfL -o /tmp/osv-scanner https://github.com/google/osv-scanner/releases/download/v$OSV_V/osv-scanner_linux_amd64
          echo \"$OSV_SHA  /tmp/osv-scanner\" | sha256sum -c -
          chmod +x /tmp/osv-scanner
      - name: Build and scan image
        run: |
          docker build -t app:ci -f $DOCKERFILE $(dirname "$DOCKERFILE")
          /tmp/osv-scanner scan image app:ci
"
fi
if [ "${ON[api]}" = 1 ]; then
add_job "  api-contract:
    name: API contract (Schemathesis)
    if: github.event_name != 'pull_request'
    runs-on: ubuntu-latest
    steps:
      - uses: $ACT_CHECKOUT
        with:
          persist-credentials: false
      - name: Schemathesis $SCHEMATHESIS_V against staging (skips until STAGING_URL is set)
        env:
          STAGING_URL: \${{ vars.STAGING_URL }}
        run: |
          if [ -z \"\$STAGING_URL\" ]; then echo \"Set repo variable STAGING_URL to enable.\"; exit 0; fi
          pipx run schemathesis==$SCHEMATHESIS_V run $OPENAPI --url \"\$STAGING_URL\"
"
fi

put .github/workflows/ci.yml <<EOF
# Generated by agent-project-init v2. Components on: $(c_on="$(for c in "${ALL[@]}"; do [ "${ON[$c]}" = 1 ] && printf '%s ' "$c"; done)"; echo "${c_on:-none (core only)}")
# Actions are pinned by commit SHA and tools by sha256. Renovate keeps them updated.
name: ci
on:
  pull_request:
  push:
    branches: [$DEFAULT_BRANCH]
  schedule:
    - cron: "17 2 * * 1"
  workflow_dispatch:
permissions:
  contents: read # read-only: every job only checks out and scans
concurrency:
  group: ci-\${{ github.ref }}
  cancel-in-progress: true
jobs:
$CI_JOBS
EOF

put .github/workflows/release.yml <<EOF
# Generated by agent-project-init v2. release-please opens a release PR from Conventional Commits.
name: release
on:
  push:
    branches: [$DEFAULT_BRANCH]
permissions: {}
concurrency:
  group: release
  cancel-in-progress: false
jobs:
  release-please:
    name: Release PR (release-please)
    runs-on: ubuntu-latest
    permissions:
      contents: write # create tags and GitHub releases
      pull-requests: write # open and update the release PR
    steps:
      - uses: $ACT_RELEASE
        with:
          config-file: release-please-config.json
          manifest-file: .release-please-manifest.json
EOF

CUR_VER="0.0.0"
[ "$RELEASE_TYPE" = node ] && CUR_VER="$(jq -r '.version // "0.0.0"' package.json)"
put release-please-config.json <<EOF
{
  "\$schema": "https://raw.githubusercontent.com/googleapis/release-please/main/schemas/config.json",
  "packages": {
    ".": {
      "release-type": "$RELEASE_TYPE",
      "changelog-path": "CHANGELOG.md"
    }
  }
}
EOF
put .release-please-manifest.json <<EOF
{
  ".": "$CUR_VER"
}
EOF

put renovate.json <<'EOF'
{
  "$schema": "https://docs.renovatebot.com/renovate-schema.json",
  "extends": ["config:recommended", "helpers:pinGitHubActionDigests", ":semanticCommits"],
  "minimumReleaseAge": "3 days",
  "labels": ["dependencies"],
  "packageRules": [
    { "matchUpdateTypes": ["major"], "dependencyDashboardApproval": true }
  ]
}
EOF

put .graphifyrc <<'EOF'
# graphify project settings (agent-project-init). Smaller default answers save tokens;
# pass --budget N on one query when the answer is missing.
query_budget=1200
query_depth=2
EOF

put .opengrep/rules/README.md <<'EOF'
# Project opengrep rules

CI runs `p/default` plus every `*.yml` / `*.yaml` in this folder.
Add a rule here when `/retro` turns a mechanical security rule into a check (with approval).
Rule syntax is Semgrep-compatible.
EOF

# ---------- web ----------
if [ "${ON[web]}" = 1 ]; then
  if ! compgen -G "$WEB_DIR/playwright.config.*" >/dev/null; then
    put "$WEB_DIR/playwright.config.ts" <<'EOF'
// Generated by agent-project-init v2. Set BASE_URL to test a deployed site.
import { defineConfig } from '@playwright/test';

const baseURL = process.env.BASE_URL || 'http://localhost:3000';

export default defineConfig({
  testDir: './tests/e2e',
  reporter: process.env.CI ? 'github' : 'list',
  use: { baseURL },
  webServer: process.env.BASE_URL
    ? undefined
    : { command: 'npm run dev', url: baseURL, reuseExistingServer: !process.env.CI, timeout: 120_000 },
});
EOF
    put "$WEB_DIR/tests/e2e/smoke.spec.ts" <<'EOF'
// Generated by agent-project-init v2: page loads, no serious accessibility issues.
import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

test('home page loads with no serious accessibility issues', async ({ page }) => {
  await page.goto('/');
  await expect(page).toHaveTitle(/.+/);
  const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa']).analyze();
  const serious = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  expect(serious).toEqual([]);
});
EOF
  fi
fi

# ---------- MCP (only for components that need it) ----------
MCP_ADD='{}'
# Lean flags: images only from an explicit screenshot (.claude/rules/browser.md keeps them to the changed
# element), errors-only console, no generated code, no page-registered tools, in-memory profile so
# parallel subagents do not collide. Snapshots after actions go to .playwright-mcp/ files, not the reply.
PW_ARGS='["--headless","--isolated","--image-responses","allow","--console-level","error","--codegen","none","--no-webmcp"]'
[ "${ON[web]}" = 1 ] && MCP_ADD="$(jq -n --arg v "$PW_MCP_V" --argjson a "$PW_ARGS" '{playwright:{command:"npx",args:(["-y",("@playwright/mcp@"+$v)] + $a)}}')"
[ "${ON[context7]}" = 1 ] && MCP_ADD="$(jq --arg v "$CONTEXT7_V" '. + {context7:{command:"npx",args:["-y",("@upstash/context7-mcp@"+$v)]}}' <<<"$MCP_ADD")"
if [ "$MCP_ADD" != '{}' ]; then
  if [ -f .mcp.json ]; then
    before="$(jq -S . .mcp.json)"
    # Existing entries win, except an unchanged playwright entry from an earlier agent-project-init
    # (v2: no lean flags, v3: --image-responses omit), which gets the current pin and flags.
    jq --argjson add "$MCP_ADD" '
      (.mcpServers.playwright.args // []) as $a
      | ["--headless","--isolated"] as $v2
      | ($v2 + ["--image-responses","omit","--console-level","error","--codegen","none","--no-webmcp"]) as $v3
      | (if ($a | length) > 2 and $a[0] == "-y" and ($a[1] | tostring | startswith("@playwright/mcp@")) and ($a[2:] == $v2 or $a[2:] == $v3)
         then del(.mcpServers.playwright) else . end)
      | .mcpServers = ($add + (.mcpServers // {}))' .mcp.json > .mcp.json.tmp
    if [ "$before" = "$(jq -S . .mcp.json.tmp)" ]; then rm -f .mcp.json.tmp
    elif cat .mcp.json.tmp > .mcp.json 2>/dev/null; then rm -f .mcp.json.tmp; WROTE+=(".mcp.json (merged)")
    else rm -f .mcp.json.tmp; OWNER_TODO+=(".mcp.json"); fi
  else
    jq -n --argjson add "$MCP_ADD" '{mcpServers:$add}' | put .mcp.json
  fi
fi

# Browser rules: loaded at start in web repos only (main session and subagents), so MAIN.md stays small.
if [ "${ON[web]}" = 1 ]; then
  put .claude/rules/browser.md <<'EOF'
# Browser checks (Playwright MCP)

Generated by agent-project-init (web). Each image and snapshot read costs tokens.

- Get refs with `browser_find` and a specific label or role ("Save customer", "textbox"), never a common word. Need a region: `browser_snapshot` with `target` or `depth`. Do not read whole `.playwright-mcp/*.yml` files.
- Screenshot only to check how something looks, and only the part that changed or the user asked about: `browser_take_screenshot` with `target` set to that element, `type: "jpeg"`. Never `fullPage`. No viewport shot when an element will do. No "before" shot unless asked.
- Text checks (copy, values, states) use `browser_find`, not images.
EOF
fi

if [ -f .mcp.json ]; then
  [ "${ON[web]}" = 0 ] && jq -e '.mcpServers.playwright' .mcp.json >/dev/null 2>&1 && \
    warn "web is off but .mcp.json still has 'playwright': remove it so its tools stop loading"
  [ "${ON[context7]}" = 0 ] && jq -e '.mcpServers.context7' .mcp.json >/dev/null 2>&1 && \
    warn "context7 is off but .mcp.json still has 'context7': remove it so its tools stop loading"
fi
[ "${ON[web]}" = 0 ] && [ -f .claude/rules/browser.md ] && \
  warn "web is off but .claude/rules/browser.md is still there: remove it so it stops loading"

# ---------- mobile ----------
if [ "${ON[mobile]}" = 1 ]; then
  put .maestro/smoke.yaml <<'EOF'
# Generated by agent-project-init v2. Run: maestro test -e APP_ID=<bundle or application id> .maestro/
appId: ${APP_ID}
---
- launchApp
- takeScreenshot: smoke-launch
EOF
fi
if [ "${ON[fastlane]}" = 1 ]; then
  put Gemfile <<EOF
source "https://rubygems.org"
gem "fastlane", "$FASTLANE_V"
EOF
  put fastlane/README.md <<'EOF'
# fastlane

Run once: `bundle install && bundle exec fastlane init`. Keep signing secrets in CI secrets, never in the repo.
EOF
fi
if [ "${ON[mobsf]}" = 1 ]; then
  put docs/security/MOBSF.md <<EOF
# MobSF scan (release builds only)

\`\`\`bash
docker pull opensecurity/mobile-security-framework-mobsf:$MOBSF_V
docker image inspect --format '{{index .RepoDigests 0}}' opensecurity/mobile-security-framework-mobsf:$MOBSF_V   # record this digest here
docker run --rm -p 127.0.0.1:8000:8000 opensecurity/mobile-security-framework-mobsf:$MOBSF_V
\`\`\`

Upload the APK or IPA at http://127.0.0.1:8000 and attach the report to the release PR.
Pinned digest: <fill after first pull>
EOF
fi

# ---------- brands ----------
if [ "${ON[brands]}" = 1 ]; then
  put scripts/build-tokens.sh <<EOF
#!/bin/sh
# Generated by agent-project-init v2. Builds every brand's tokens with Style Dictionary $SD_V.
set -eu
found=0
for cfg in brands/*/tokens/sd.config.json brands/*/tokens/sd.mobile.config.json; do
  case "\$cfg" in brands/_template/*) continue ;; esac
  [ -f "\$cfg" ] || continue
  found=1
  echo "tokens: \$cfg"
  npx --yes style-dictionary@$SD_V build --config "\$cfg"
done
[ "\$found" = 1 ] || echo "tokens: no brands/<slug>/tokens/sd*.config.json found"
EOF
  chmod +x scripts/build-tokens.sh 2>/dev/null || true
  for b in "${BRANDS[@]}"; do
    base="brands/$b/tokens"
    if [ ! -d "$base/src" ] && [ -d "$TEMPLATE/brands/_template/tokens/src" ]; then
      mkdir -p "$base/src"; cp -rn "$TEMPLATE/brands/_template/tokens/src/." "$base/src/"
      WROTE+=("$base/src/ (seed tokens)")
    fi
    # CSS gets every token (src/**, incl. src/web/). Mobile gets only shared tokens (src/*.json):
    # web-only types such as fontFamily stay out of Swift and Android XML.
    jq -n --arg b "$base" '{source:[($b+"/src/**/*.json")],
      platforms:{css:{transformGroup:"css",buildPath:($b+"/build/css/"),files:[{destination:"variables.css",format:"css/variables"}]}}}' \
      | put "$base/sd.config.json"
    if [ "${ON[mobile]}" = 1 ]; then
      jq -n --arg b "$base" '{source:[($b+"/src/*.json")],
        platforms:{
          ios:{transformGroup:"ios-swift",buildPath:($b+"/build/ios/"),files:[{destination:"BrandTokens.swift",format:"ios-swift/class.swift",options:{className:"BrandTokens"}}]},
          android:{transformGroup:"android",buildPath:($b+"/build/android/"),files:[{destination:"colors.xml",format:"android/colors"},{destination:"dimens.xml",format:"android/dimens"}]}}}' \
        | put "$base/sd.mobile.config.json"
    fi
  done
fi

# ---------- state file ----------
# 'sandbox' and 'secrets' are owner-kept keys: carried over as they are.
OWNER_KEYS='{"sandbox":{"allowedDomains":[]},"secrets":{"ci":[]}}'
if [ -f .agent-stack.json ]; then
  OWNER_KEYS="$(jq -c --argjson d "$OWNER_KEYS" '$d * {sandbox: (.sandbox // {}), secrets: (.secrets // {})}' .agent-stack.json)"
fi
state="$(jq -n --argjson v "$INIT_VERSION" --arg d "$(date -u +%F)" \
  --arg web "${ON[web]}" --arg api "${ON[api]}" --arg mobile "${ON[mobile]}" --arg container "${ON[container]}" \
  --arg brands "${ON[brands]}" --arg fastlane "${ON[fastlane]}" --arg mobsf "${ON[mobsf]}" --arg context7 "${ON[context7]}" \
  --arg web_dir "$WEB_DIR" --arg openapi "$OPENAPI" --arg dockerfile "$DOCKERFILE" --arg rt "$RELEASE_TYPE" \
  --arg forced "$(for c in $(echo "$WITH" | tr ',' ' '); do [ "${ON[$c]:-0}" = 1 ] && printf '%s,' "$c"; done)" \
  '{version:$v, updated:$d,
    components:{web:($web=="1"),api:($api=="1"),mobile:($mobile=="1"),container:($container=="1"),
                brands:($brands=="1"),fastlane:($fastlane=="1"),mobsf:($mobsf=="1"),context7:($context7=="1")},
    forced:($forced | split(",") | map(select(length > 0)) | unique),
    paths:{web_dir:$web_dir,openapi:$openapi,dockerfile:$dockerfile}, release_type:$rt}' | jq --argjson o "$OWNER_KEYS" '. + $o')"
if [ ! -f .agent-stack.json ] || [ "$(jq -S 'del(.updated)' .agent-stack.json)" != "$(jq -S 'del(.updated)' <<<"$state")" ]; then
  echo "$state" > .agent-stack.json; WROTE+=(".agent-stack.json")
fi

# ---------- project sandbox settings (.claude/settings.json) ----------
# Domains: component needs + owner extras in .agent-stack.json (.sandbox.allowedDomains).
# denyWrite: sandboxed commands must not change git hooks/config or Claude/MCP settings
# (git network commands and gh run outside the sandbox; these files would steer them).
# On Linux a denyWrite path must exist, so settings.local.json is created empty.
DOMAINS='[]'
[ "${ON[web]}" = 1 ] && DOMAINS="$(jq -c '. + ["cdn.playwright.dev","playwright.download.prss.microsoft.com"]' <<<"$DOMAINS")"
[ "${ON[mobile]}" = 1 ] && DOMAINS="$(jq -c '. + ["services.gradle.org","plugins.gradle.org","dl.google.com","maven.google.com","repo.maven.apache.org","repo1.maven.org","pub.dev","storage.googleapis.com"]' <<<"$DOMAINS")"
[ "${ON[fastlane]}" = 1 ] && DOMAINS="$(jq -c '. + ["rubygems.org","index.rubygems.org"]' <<<"$DOMAINS")"
DOMAINS="$(jq -c --argjson o "$OWNER_KEYS" '. + ($o.sandbox.allowedDomains // []) | unique' <<<"$DOMAINS")"
SB_ADD="$(jq -cn --argjson d "$DOMAINS" '{sandbox:{
  network:{allowedDomains:$d},
  filesystem:{denyWrite:["./.git/hooks","./.git/config","./.claude/settings.json","./.claude/settings.local.json","./.mcp.json"]}}}')"
mkdir -p .claude
[ -e .claude/settings.local.json ] || { echo '{}' > .claude/settings.local.json 2>/dev/null && WROTE+=(".claude/settings.local.json (empty)"); }
if [ -f .claude/settings.json ]; then
  cur="$(jq -S . .claude/settings.json)"
  new="$(jq -S --argjson a "$SB_ADD" '
    def ounion($x; $y): reduce $y[] as $i ($x; if index([$i]) then . else . + [$i] end);
    .sandbox.network.allowedDomains = ounion(.sandbox.network.allowedDomains // []; $a.sandbox.network.allowedDomains)
    | .sandbox.filesystem.denyWrite = ounion(.sandbox.filesystem.denyWrite // []; $a.sandbox.filesystem.denyWrite)' .claude/settings.json)"
  if [ "$cur" != "$new" ]; then
    if printf '%s\n' "$new" > .claude/settings.json 2>/dev/null; then WROTE+=(".claude/settings.json (sandbox merged)")
    else OWNER_TODO+=(".claude/settings.json"); fi
  fi
else
  put .claude/settings.json < <(jq -S . <<<"$SB_ADD")
fi

# ---------- install hooks ----------
if git rev-parse --git-dir >/dev/null 2>&1; then
  if have lefthook; then lefthook install >/dev/null && log "lefthook hooks installed"
  else warn "lefthook not on PATH: run bootstrap.sh, then 'lefthook install'"; fi
else
  warn "not a git repo: run 'git init' and 'lefthook install' later"
fi

# ---------- report ----------
echo
log "wrote ${#WROTE[@]} item(s)"; for w in "${WROTE[@]}"; do echo "  + $w"; done
[ ${#SKIPPED[@]} -gt 0 ] && { log "kept ${#SKIPPED[@]} existing file(s)"; for s in "${SKIPPED[@]}"; do echo "  = $s"; done; }
[ ${#OWNER_TODO[@]} -gt 0 ] && warn "not writable here (sandbox protects them): ${OWNER_TODO[*]}. Owner: run 'agent-project-init' in your own terminal to update them."
echo
log "manual steps:"
n=0; step() { n=$((n+1)); echo "  $n. $*"; }
step "Install the Renovate GitHub App on this repo (https://github.com/apps/renovate)."
step "Protect '$DEFAULT_BRANCH': require the ci jobs, block force push."
step "Fill .github/CODEOWNERS and the contact in SECURITY.md."
[ "${ON[web]}" = 1 ] && step "In $WEB_DIR: npm i -D @playwright/test@$PLAYWRIGHT_V @axe-core/playwright@$AXE_V ; check the dev command in playwright.config.ts"
[ "${ON[api]}" = 1 ] && step "Set repo variable STAGING_URL to turn on contract tests."
[ "${ON[mobile]}" = 1 ] && step "Install Maestro on the dev machine and set APP_ID; see .maestro/smoke.yaml."
[ "${ON[brands]}" = 1 ] && step "Run 'sh scripts/build-tokens.sh', commit tokens/build/, then set up diagram style from brands/<slug>/tokens/build/css/."
step "Secrets (owner, in your terminal): 'agent-secrets set NAME', then 'agent-secrets allow NAME \"<exact command>\"'. CI secret names go in .agent-stack.json (.secrets.ci); check with 'agent-secrets ci-check'."
step "Sandbox domains: add extra hosts to .agent-stack.json (.sandbox.allowedDomains) and run agent-project-init again."
exit 0
