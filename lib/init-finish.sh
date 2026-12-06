#!/usr/bin/env bash
# agent-project-init part: state file, project sandbox settings, hook install, report. Sourced by project-init.sh in order; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in project-init.sh and the earlier parts

# ---------- state file ----------
# Every key agent-project-init does not manage is the owner's and is carried over as it is
# ('sandbox', 'secrets', and any key the owner added).
OWNER_KEYS='{"sandbox":{"allowedDomains":[]},"secrets":{"ci":[]}}'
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

# ---------- project sandbox settings (.claude/settings.json) ----------
json_fmt() { # json_fmt <file>: jq flags for the file's own indent (tab or 1 to 7 spaces, default 2)
  local ind; ind="$(grep -m1 -oE '^[[:space:]]+"' "$1" 2>/dev/null | tr -d '"' || true)"
  case "$ind" in
    "") echo "--indent 2" ;;
    *$'\t'*) echo "--tab" ;;
    *) if [ "${#ind}" -le 7 ]; then echo "--indent ${#ind}"; else echo "--indent 2"; fi ;;
  esac
}
json_add_key() { # json_add_key <file> <key> <json>: the file plus one top-level key, as text; every existing byte kept
  local txt body head ind blk sep fmt
  txt="$(cat "$1")"; body="${txt%"${txt##*[![:space:]]}"}"
  [ "${body: -1}" = "}" ] || return 1
  head="${body%\}}"; head="${head%"${head##*[![:space:]]}"}"
  ind="$(grep -m1 -oE '^[[:space:]]+"' "$1" | tr -d '"' || true)"; [ -n "$ind" ] || ind="  "
  fmt="$(json_fmt "$1")"
  # shellcheck disable=SC2086  # $fmt is one or two jq flags
  blk="$(jq $fmt . <<<"$3" | sed "2,\$s/^/$ind/")"
  sep=","; [ "${head: -1}" = "{" ] && sep=""
  printf '%s%s\n%s"%s": %s\n}\n' "$head" "$sep" "$ind" "$2" "$blk"
}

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
  new="$(jq --argjson a "$SB_ADD" '
    def ounion($x; $y): reduce $y[] as $i ($x; if index([$i]) then . else . + [$i] end);
    .sandbox.network.allowedDomains = ounion(.sandbox.network.allowedDomains // []; $a.sandbox.network.allowedDomains)
    | .sandbox.filesystem.denyWrite = ounion(.sandbox.filesystem.denyWrite // []; $a.sandbox.filesystem.denyWrite)' .claude/settings.json)"
  if [ "$cur" != "$(jq -S . <<<"$new")" ]; then
    # no sandbox block yet: add it as text, the owner's lines stay byte for byte; else rewrite in the file's own indent
    out=""
    if jq -e 'has("sandbox") | not' .claude/settings.json >/dev/null; then
      out="$(json_add_key .claude/settings.json sandbox "$(jq -c .sandbox <<<"$SB_ADD")")" || out=""
      [ -n "$out" ] && [ "$(jq -S . <<<"$out" 2>/dev/null)" = "$(jq -S . <<<"$new")" ] || out=""
    fi
    # shellcheck disable=SC2046  # json_fmt prints jq flags
    [ -n "$out" ] || out="$(jq $(json_fmt .claude/settings.json) . <<<"$new")"
    if printf '%s\n' "$out" > .claude/settings.json 2>/dev/null; then WROTE+=(".claude/settings.json (sandbox merged)")
    else OWNER_TODO+=(".claude/settings.json"); fi
  fi
else
  put .claude/settings.json < <(jq -S . <<<"$SB_ADD")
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
[ ${#OWNER_TODO[@]} -gt 0 ] && warn "not writable here (sandbox protects them): ${OWNER_TODO[*]}. Owner: run 'agent-project-init' in your own terminal to update them."
echo
log "manual steps:"
n=0; step() { n=$((n+1)); echo "  $n. $*"; }
if [ "$FORGE" = github ]; then
  step "Install the Renovate GitHub App on this repo (https://github.com/apps/renovate)."
else
  gh_only=""
  for f in .github/workflows/ci.yml .github/workflows/release.yml release-please-config.json .release-please-manifest.json renovate.json .github/CODEOWNERS; do
    [ -n "${PREV_FILE[$f]:-}" ] && [ -e "$f" ] && gh_only="$gh_only $f"
  done
  [ -z "$gh_only" ] || step "GitHub-only files from an earlier run, unused on $FORGE: delete them unless you need them:$gh_only"
  step "CI: add these checks to your own workflow$([ "$FORGE" = forgejo ] && echo ' in .forgejo/workflows/'): gitleaks, 'sh scripts/check-file-size.sh --ci origin/$DEFAULT_BRANCH' (fetch-depth 0), osv-scanner, opengrep. The kit writes no workflow here: runner labels and action sources differ per instance."
fi
[ "${OWN_HOOKS:-0}" = 1 ] && step "Move your own git hook commands into lefthook.yml, then run 'lefthook install' (it renames hooks it replaces to .old)."
# repos set up before the file size limit keep their own lefthook.yml and ci.yml (never overwritten)
if [ -f lefthook.yml ] && ! grep -q check-file-size lefthook.yml; then
  step "lefthook.yml: under pre-commit commands add 'file-size: {run: sh scripts/check-file-size.sh {staged_files}}'."
fi
if [ "$FORGE" = github ] && [ -f .github/workflows/ci.yml ] && ! grep -q check-file-size .github/workflows/ci.yml; then
  step "ci.yml: add a job that runs 'sh scripts/check-file-size.sh --ci origin/<base branch>' on pull requests (checkout with fetch-depth: 0)."
fi
step "Protect '$DEFAULT_BRANCH': require the CI checks, block force push."
case "$FORGE" in
  github) step "Fill .github/CODEOWNERS and the contact in SECURITY.md." ;;
  forgejo) step "Fill .forgejo/CODEOWNERS (path regex, then @owner) and the contact in SECURITY.md." ;;
  *) step "Fill the contact in SECURITY.md; add CODEOWNERS where your forge reads it." ;;
esac
[ "${ON[web]}" = 1 ] && step "In $WEB_DIR: npm i -D @playwright/test@$PLAYWRIGHT_V @axe-core/playwright@$AXE_V ; check the dev command in playwright.config.ts"
[ "${ON[api]}" = 1 ] && [ "$FORGE" = github ] && step "Set repo variable STAGING_URL to turn on contract tests."
[ "${ON[mobile]}" = 1 ] && step "Install Maestro on the dev machine and set APP_ID; see .maestro/smoke.yaml."
[ "${ON[brands]}" = 1 ] && step "Run 'sh scripts/build-tokens.sh', commit tokens/build/, then set up diagram style from brands/<slug>/tokens/build/css/."
step "Secrets (owner, in your terminal): 'agent-secrets set NAME', then 'agent-secrets allow NAME \"<exact command>\"'. CI secret names go in .agent-stack.json (.secrets.ci); check with 'agent-secrets ci-check'."
step "Sandbox domains: add extra hosts to .agent-stack.json (.sandbox.allowedDomains) and run agent-project-init again."
exit 0
