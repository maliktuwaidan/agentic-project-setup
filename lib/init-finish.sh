#!/usr/bin/env bash
# agent-project-init part: state file, hook install, report. Sourced by project-init.sh in order; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in project-init.sh and the earlier parts

# ---------- state file ----------
# Every key agent-project-init does not manage is the owner's and is carried over as it is
# ('secrets', an old 'sandbox' key, and any key the owner added).
OWNER_KEYS='{"secrets":{"ci":[]}}'
if [ -f .agent-stack.json ]; then
  OWNER_KEYS="$(jq -c --argjson d "$OWNER_KEYS" '$d * del(.version, .updated, .components, .forced, .disabled, .paths, .release_type, .files, .forge)' .agent-stack.json)"
fi
# generated files this run or earlier that still exist (an owner-deleted file stays listed, so it is not re-created)
FILES_JSON="$( { for f in "${!PREV_FILE[@]}"; do echo "$f"; done; for f in "${GEN[@]}"; do [ ! -e "$f" ] || echo "$f"; done; } | sort -u | jq -R . | jq -sc .)"
state="$(jq -n --argjson v "$INIT_VERSION" --arg d "$(date -u +%F)" \
  --arg web "${ON[web]}" --arg api "${ON[api]}" --arg mobile "${ON[mobile]}" --arg container "${ON[container]}" \
  --arg brands "${ON[brands]}" --arg fastlane "${ON[fastlane]}" --arg mobsf "${ON[mobsf]}" --arg context7 "${ON[context7]}" \
  --arg web_dir "$WEB_DIR" --arg openapi "$OPENAPI" --arg dockerfile "$DOCKERFILE" --arg rt "$RELEASE_TYPE" --arg forge "$FORGE" \
  --arg forced "$(for c in $(echo "$WITH" | tr ',' ' '); do [ "${ON[$c]:-0}" = 1 ] && printf '%s,' "$c"; done)" \
  --arg disabled "$WITHOUT" --argjson files "$FILES_JSON" \
  '{version:$v, updated:$d,
    components:{web:($web=="1"),api:($api=="1"),mobile:($mobile=="1"),container:($container=="1"),
                brands:($brands=="1"),fastlane:($fastlane=="1"),mobsf:($mobsf=="1"),context7:($context7=="1")},
    forced:($forced | split(",") | map(select(length > 0)) | unique),
    disabled:($disabled | split(",") | map(select(length > 0)) | unique), files:$files,
    paths:{web_dir:$web_dir,openapi:$openapi,dockerfile:$dockerfile}, release_type:$rt, forge:$forge}' | jq --argjson o "$OWNER_KEYS" '. + $o')"
if [ ! -f .agent-stack.json ] || [ "$(jq -S 'del(.updated)' .agent-stack.json)" != "$(jq -S 'del(.updated)' <<<"$state")" ]; then
  echo "$state" > .agent-stack.json; WROTE+=(".agent-stack.json")
fi

# ---------- old project sandbox block (decision 31) ----------
# The kit no longer writes .claude/settings.json. An old kit sandbox block does nothing (no "enabled": true).
# It is reported; --drop-old-sandbox removes it, but only when every value in it is one the kit wrote:
# component domains, the owner's .agent-stack.json .sandbox.allowedDomains, and the kit denyWrite paths.
OLD_SB=0
KIT_SB_DOMAINS='["cdn.playwright.dev","playwright.download.prss.microsoft.com","services.gradle.org","plugins.gradle.org",
  "dl.google.com","maven.google.com","repo.maven.apache.org","repo1.maven.org","pub.dev","storage.googleapis.com",
  "rubygems.org","index.rubygems.org"]'
KIT_SB_DENY='["./.git/hooks","./.git/config","./.claude/settings.json","./.claude/settings.local.json","./.mcp.json"]'
json_indent() { # json_indent <file>: jq flags for the file's own indent (tab or 1 to 7 spaces, default 2)
  local ind; ind="$(grep -m1 -oE '^[[:space:]]+"' "$1" 2>/dev/null | tr -d '"' || true)"
  case "$ind" in "") echo "--indent 2" ;; *$'\t'*) echo "--tab" ;; *) [ "${#ind}" -le 7 ] && echo "--indent ${#ind}" || echo "--indent 2" ;; esac
}
if [ -f .claude/settings.json ] && jq -e 'has("sandbox")' .claude/settings.json >/dev/null 2>&1; then
  OLD_SB=1
  if [ "$DROP_SB" = 1 ]; then
    sb_extra="$(jq -r --argjson d "$KIT_SB_DOMAINS" --argjson w "$KIT_SB_DENY" --argjson o "$OWNER_KEYS" '
      .sandbox as $s | ($d + ($o.sandbox.allowedDomains // [])) as $kd
      | [ (($s | keys) - ["network", "filesystem"])[],
          ((($s.network // {}) | keys) - ["allowedDomains"] | map("network." + .))[],
          ((($s.filesystem // {}) | keys) - ["denyWrite"] | map("filesystem." + .))[],
          ((($s.network.allowedDomains // []) - $kd)[]),
          ((($s.filesystem.denyWrite // []) - $w)[]) ] | join(", ")' .claude/settings.json)"
    if [ -n "$sb_extra" ]; then
      OLD_SB=2
    else
      # shellcheck disable=SC2046  # json_indent prints jq flags
      sb_new="$(jq $(json_indent .claude/settings.json) 'del(.sandbox)' .claude/settings.json)"
      if [ "$sb_new" = "{}" ] && [ -n "${PREV_FILE[.claude/settings.json]:-}" ]; then
        rm -f .claude/settings.json && WROTE+=(".claude/settings.json (removed: only the old kit sandbox block)") && OLD_SB=0
      elif printf '%s\n' "$sb_new" > .claude/settings.json 2>/dev/null; then
        WROTE+=(".claude/settings.json (old kit sandbox block removed)"); OLD_SB=0
      else OWNER_TODO+=(".claude/settings.json"); fi
    fi
  fi
fi

# ---------- install hooks ----------
if git rev-parse --git-dir >/dev/null 2>&1; then
  hooks_dir="$(git rev-parse --git-path hooks)"; own=""
  for h in pre-commit commit-msg; do
    [ -f "$hooks_dir/$h" ] && ! grep -q lefthook "$hooks_dir/$h" && own="$own $h"
  done
  # another hook manager (husky and the like) sets core.hooksPath: leave it alone unless lefthook owns it
  hp="$(git config --get core.hooksPath || true)"
  if [ -n "$hp" ] && ! grep -qs lefthook "$hp/pre-commit"; then own="$own core.hooksPath=$hp"; hp=""; fi
  if ! have lefthook; then warn "lefthook not on PATH: run bootstrap.sh, then 'lefthook install'"
  elif [ -n "$own" ]; then
    warn "own git hooks found (${own# }): lefthook not installed, so they keep running"
    OWN_HOOKS=1
  else lefthook install >/dev/null && log "lefthook hooks installed"; fi
else
  warn "not a git repo: run 'git init' and 'lefthook install' later"
fi

# ---------- report ----------
echo
log "wrote ${#WROTE[@]} item(s)"; for w in "${WROTE[@]}"; do echo "  + $w"; done
[ ${#SKIPPED[@]} -gt 0 ] && { log "kept ${#SKIPPED[@]} existing file(s)"; for s in "${SKIPPED[@]}"; do echo "  = $s"; done; }
[ ${#REMOVED[@]} -gt 0 ] && { log "not re-created (you deleted them): ${#REMOVED[@]}"; for s in "${REMOVED[@]}"; do echo "  - $s"; done; }
[ ${#OWNER_TODO[@]} -gt 0 ] && warn "not writable here: ${OWNER_TODO[*]}. Owner: run 'agent-project-init' in your own terminal to update them."
echo
log "manual steps:"
n=0; step() { n=$((n+1)); echo "  $n. $*"; }
if [ "$FORGE" = github ]; then
  step "Install the Renovate GitHub App on this repo (https://github.com/apps/renovate)."
else
  gh_only=""
  for f in .github/workflows/ci.yml .github/workflows/security.yml scripts/security-gate.sh .github/workflows/docs.yml .github/workflows/release.yml release-please-config.json .release-please-manifest.json renovate.json .github/CODEOWNERS; do
    [ -n "${PREV_FILE[$f]:-}" ] && [ -e "$f" ] && gh_only="$gh_only $f"
  done
  [ -z "$gh_only" ] || step "GitHub-only files from an earlier run, unused on $FORGE: delete them unless you need them:$gh_only"
  case "$FORGE" in forgejo|gitea) ciw=" in .$FORGE/workflows/" ;; gitlab) ciw=" in .gitlab-ci.yml" ;; bitbucket) ciw=" in bitbucket-pipelines.yml" ;; *) ciw="" ;; esac
  step "CI: add to your own workflow$ciw: on pull requests 'sh scripts/check-file-size.sh --ci origin/$DEFAULT_BRANCH' (fetch-depth 0) and 'sh scripts/check-docs.sh'; on a schedule every 3 days gitleaks, osv-scanner, opengrep. Deploy only after a passing scan at most 3 days old. The kit writes no workflow here: runner labels and action sources differ per instance."
fi
[ "${OWN_HOOKS:-0}" = 1 ] && step "Move your own git hook commands into lefthook.yml, then run 'lefthook install' (it renames hooks it replaces to .old)."
if [ -f CLAUDE.md ] && [ ! -e AGENTS.md ]; then
  step "Project rules for any AI: 'git mv CLAUDE.md AGENTS.md && ln -s AGENTS.md CLAUDE.md && git add CLAUDE.md'. Other AI tools read AGENTS.md; Claude Code loads the same text through the link."
fi
# repos set up before the file size limit keep their own lefthook.yml and ci.yml (never overwritten)
if [ -f lefthook.yml ] && ! grep -q check-file-size lefthook.yml; then
  step "lefthook.yml: under pre-commit commands add 'file-size: {run: sh scripts/check-file-size.sh {staged_files}}'."
fi
if [ "$FORGE" = github ] && [ -f .github/workflows/ci.yml ] && ! grep -q check-file-size .github/workflows/ci.yml; then
  step "ci.yml: add a job that runs 'sh scripts/check-file-size.sh --ci origin/<base branch>' on pull requests (checkout with fetch-depth: 0)."
fi
# repos set up before decision 39: security scans move from every PR, push and commit to security.yml every 3 days
if grep -qs 'gitleaks git --pre-commit' lefthook.yml; then
  step "lefthook.yml: delete the pre-commit 'secrets' command (gitleaks now runs in the security scan every 3 days), then 'lefthook install'."
fi
if [ "$FORGE" = github ] && grep -qs 'gitleaks' .github/workflows/ci.yml && [ -f .github/workflows/security.yml ]; then
  step "ci.yml: delete the jobs secrets, sast, deps, workflows and image (if present): security.yml runs them every 3 days. Then remove them from the required checks on '$DEFAULT_BRANCH'."
fi
# web repos set up before decision 40: e2e moves from every PR to pre-push on the server
if [ "${ON[web]}" = 1 ] && [ -f lefthook.yml ] && ! grep -q e2e-push lefthook.yml; then
  step "lefthook.yml: add 'pre-push: {commands: {e2e: {glob: \"<web dir>/*.{js,jsx,ts,tsx,mjs,cjs,vue,svelte,astro,css,scss,html,json}\", run: sh scripts/e2e-push.sh}}}', then 'lefthook install'."
fi
if [ "${ON[web]}" = 1 ] && [ "$FORGE" = github ] && grep -qs '^  e2e:' .github/workflows/ci.yml && ! grep -qs "event_name == 'schedule'" .github/workflows/ci.yml; then
  step "ci.yml: give the e2e job \"if: github.event_name == 'schedule' || github.event_name == 'workflow_dispatch'\" and set the schedule to every 3 days ('41 3 */3 * *'): pre-push runs e2e now. Then remove e2e from the required checks."
fi
if [ "$FORGE" = github ] && [ -f scripts/security-gate.sh ]; then
  step "Deploy: run 'sh scripts/security-gate.sh' as the first step of every deploy (job permissions 'actions: read', env GH_TOKEN). It blocks unless security.yml passed in the last 72 h. See docs/DEPLOY.md."
fi
# project docs (decision 74): a pull request is held until every one is filled in
docs_left="$(sh scripts/check-docs.sh 2>&1 | sed -n 's/^check-docs: \([0-9]* of [0-9]*\) project docs do not pass.*/\1/p')" || true
[ -z "$docs_left" ] || step "Fill in docs/project/ ($docs_left not done): ask the agent 'fill in the project docs from the code'. Pull requests are held until 'sh scripts/check-docs.sh' passes."
if [ -f AGENTS.md ] && ! grep -q 'docs/project' AGENTS.md CLAUDE.md 2>/dev/null; then
  step "AGENTS.md: add one pointer, so agents find the docs: 'project docs (architecture, flows, deployment, network, stack, product): docs/project/, read only the one you need'."
fi
step "Protect '$DEFAULT_BRANCH': require the CI checks (also 'Project docs'), block force push."
case "$FORGE" in
  github) step "Fill .github/CODEOWNERS and the contact in SECURITY.md." ;;
  forgejo|gitea) step "Fill .$FORGE/CODEOWNERS (path regex, then @owner) and the contact in SECURITY.md." ;;
  gitlab) step "Fill .gitlab/CODEOWNERS (path, then @owner) and the contact in SECURITY.md." ;;
  *) step "Fill the contact in SECURITY.md; add CODEOWNERS where your forge reads it." ;;
esac
[ "${ON[web]}" = 1 ] && step "In $WEB_DIR: npm i -D @playwright/test@$PLAYWRIGHT_V @axe-core/playwright@$AXE_V ; check the dev command in playwright.config.ts"
[ "${ON[api]}" = 1 ] && [ "$FORGE" = github ] && step "Set repo variable STAGING_URL to turn on contract tests."
[ "${ON[mobile]}" = 1 ] && step "Install Maestro on the dev machine and set APP_ID; see .maestro/smoke.yaml."
[ "${ON[brands]}" = 1 ] && step "Run 'sh scripts/build-tokens.sh', commit tokens/build/, then set up diagram style from brands/<slug>/tokens/build/css/."
pr_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/private-repos"
if [ "$FORGE" != github ] || [ "$(cat "$pr_cfg" 2>/dev/null)" = on ]; then
  step "Private repo, other forge, or private dependencies: run 'agent-repo-access setup' (then 'agent-repo-access deps') in your terminal. It sets push auth, the PR token and the merge policy."
fi
step "Secrets (owner, in your terminal): 'agent-secrets set NAME', then 'agent-secrets allow NAME \"<exact command>\"'. CI secret names go in .agent-stack.json (.secrets.ci); check with 'agent-secrets ci-check'."
[ "$OLD_SB" = 1 ] && step "The 'sandbox' block in .claude/settings.json is from an older kit and does nothing now (no sandbox): 'agent-project-init --drop-old-sandbox' removes it."
[ "$OLD_SB" = 2 ] && step "The old 'sandbox' block in .claude/settings.json was kept: it has values the kit never wrote ($sb_extra). It does nothing now; edit it by hand."
exit 0
