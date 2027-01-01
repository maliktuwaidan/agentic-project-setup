#!/usr/bin/env bash
# agent-repo-access part: setup, check, rotate, remove for one repo. Sourced by repo-access.sh.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in repo-access.sh and the other parts

KEY_NAME="SSH_DEPLOY"   # per repo, in the agent-secrets store

in_repo() { ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "run it inside a git repo"; cd "$ROOT" || exit 1; }
pick_source() {
  local rs; rs="$(git remote)"; [ -n "$rs" ] || die "no git remote in this repo"
  [ -n "$SOURCE" ] || SOURCE="$(state_get .remote)"
  if [ -z "$SOURCE" ]; then
    if [ "$(wc -l <<<"$rs")" = 1 ]; then SOURCE="$rs"
    else SOURCE="$(ask "Remotes: $(tr '\n' ' ' <<<"$rs"). Which one is the source of truth?" origin)"; fi
  fi
  git remote get-url "$SOURCE" >/dev/null 2>&1 || die "no remote '$SOURCE'"
  parse_url "$(git remote get-url "$SOURCE")"
  [ "$U_SCHEME" != file ] || die "remote '$SOURCE' is a local path: nothing to set up"
}
pick_forge() {
  local d
  [ -n "$FORGE" ] || FORGE="$(state_get .forge)"
  if [ -z "$FORGE" ]; then d="$(forge_of_host "$U_HOST")"; FORGE="$(ask "Forge type of $U_HOST (github|gitlab|forgejo|gitea|bitbucket|gerrit|other)" "$d")"; fi
  case "$FORGE" in github|gitlab|forgejo|gitea|bitbucket|gerrit|other) ;; *) die "unknown forge type: $FORGE" ;; esac
}
public_fetch() { GIT_TERMINAL_PROMPT=0 timeout 30 git -c credential.helper= ls-remote --exit-code "$(https_url)" HEAD >/dev/null 2>&1; }

# ---------- push auth ----------
add_deploy_key() {
  local pub title t="" slug="${U_PATH}"
  pub="$("$SECRETS" ssh-pub "$KEY_NAME")"; title="agent-stack $(uname -n | cut -d. -f1)"
  if asking && api_ok "$FORGE" && { use_gh "$FORGE" || have forge; }; then
    read -r -s -p "Admin token to add the deploy key now (used once, not stored; Enter: add it by hand): " t || true; echo >&2
  fi
  if [ -n "$t" ] && use_gh "$FORGE" && GH_TOKEN="$t" gh api -X POST "repos/$slug/keys" -f title="$title" -f key="$pub" -F read_only=false >/dev/null 2>&1; then
    info "deploy key added on GitHub (write access)"; t=""; return 0
  elif [ -n "$t" ] && ! use_gh "$FORGE" && FORGE_TOKEN="$t" forge --forge-type "$FORGE" --remote "$SOURCE" deploy-key add --title "$title" --key "$pub" --read-only=false >/dev/null 2>&1; then
    info "deploy key added on $U_HOST (write access)"; t=""; return 0
  elif [ -z "$t" ] && use_gh "$FORGE" && have gh && gh api "repos/$slug/keys" --jq '.[].key' 2>/dev/null | grep -qxF "$(cut -d' ' -f1,2 <<<"$pub")"; then
    info "deploy key already on GitHub"; return 0
  fi
  t=""
  [ "$FORGE" != bitbucket ] || info "note: Bitbucket Cloud repository keys are read-only; use --access https to push"
  printf '\nAdd this deploy key by hand, with write access:\n  %s\n  Title: %s\n  %s\nThen run: agent-repo-access check\n\n' "$(key_page "$FORGE")" "$title" "$pub" >&2
}
setup_ssh() {
  "$SECRETS" ssh-pub "$KEY_NAME" >/dev/null 2>&1 || "$SECRETS" ssh-new "$KEY_NAME" --repo --comment "agent-stack $(uname -n | cut -d. -f1) $U_PATH" >/dev/null
  trust_host "$U_HOST" "$([ "$U_SCHEME" = ssh ] && echo "${U_PORT:-22}" || echo 22)"
  add_deploy_key
  if [ "$U_SCHEME" = ssh ]; then :
  elif public_fetch; then git remote set-url --push "$SOURCE" "$(ssh_url)"; info "fetch stays on HTTPS (public); push over SSH"
  else git remote set-url "$SOURCE" "$(ssh_url)"; info "remote $SOURCE now uses SSH: $(ssh_url)"; fi
  git config --local core.sshCommand "$SECRETS ssh $KEY_NAME"
}
drop_helpers() { # the local helpers this command wrote: per host, or the any-host one of older installs
  local k
  for k in $(git config --local --name-only --get-regexp '^credential\..*helper$' ' git-credential .* --repo-dir ' 2>/dev/null); do
    git config --local --unset-all "$k" '^$| git-credential .* --repo-dir ' || true   # the user's own stay
  done
}
set_helper() { # set_helper TOKEN USER: this repo and its host only; '' first clears helpers from other config files
  local h="$U_HOST" k
  [ "$U_SCHEME" != https ] || h="$U_HOST${U_PORT:+:$U_PORT}"   # an https remote keeps its port; https_url has none
  k="credential.https://$h.helper"
  drop_helpers
  git config --local --add "$k" ''
  git config --local --add "$k" "!$SECRETS git-credential $1 --user $2 --repo-dir $ROOT"
}
store_token() { # store_token NAME WHY: hidden prompt (owner); without a terminal print the step
  has_secret "$1" && return 0
  if tty_ok; then info "$2"; "$SECRETS" set "$1" --repo || die "token not stored"
  else info "no terminal: run in this repo 'agent-secrets set $1', then 'agent-repo-access setup' again"; return 1; fi
}
setup_https() {
  local tn user; tn="$(token_name "$FORGE")"
  user="${USER_OPT:-$(state_get .user)}"; [ -n "$user" ] || user="$(default_user "$FORGE")"
  [ -n "$user" ] || user="$(ask "User name that goes with the token on $U_HOST" "")"
  [ -n "$user" ] || die "--user is needed for $FORGE"
  store_token "$tn" "HTTPS token for $U_HOST (repo read and write$(api_ok "$FORGE" && echo ', plus PR and merge'))" || true
  set_helper "$tn" "$user"; USER_OPT="$user"
  [ "$U_SCHEME" = https ] || { git remote set-url "$SOURCE" "$(https_url)"; info "remote $SOURCE now uses HTTPS: $(https_url)"; }
}
setup_gh() {
  [ "$FORGE" = github ] || die "--access gh is for GitHub only"
  gh auth status >/dev/null 2>&1 || die "gh is not logged in (gh auth login)"
  gh auth setup-git >/dev/null; [ "$U_SCHEME" = https ] || git remote set-url "$SOURCE" "$(https_url)"
  info "git uses the gh login for $U_HOST"
}

# ---------- PR and merge ----------
setup_api() { # sets TOKEN ('' = gh login, '-' = push only)
  local tn tool; tn="$(token_name "$FORGE")"; tool="$(token_tool "$FORGE")"
  TOKEN="-"; api_ok "$FORGE" || return 0
  if use_gh "$FORGE" && ! has_secret "$tn" && have gh && gh repo view "$U_PATH" >/dev/null 2>&1; then TOKEN=""; return 0; fi
  if has_secret "$tn" || { ask_yn "Store an API token for PRs and merges on $U_HOST?" y && store_token "$tn" "API token for $U_HOST (PRs, merges, CI status)"; }; then
    TOKEN="$tn"
    if tty_ok; then "$SECRETS" allow "$tn" "$tool *" --repo >/dev/null 2>&1 || true
    else info "owner, in a terminal: agent-secrets allow $tn '$tool *'"; fi
  fi
}
write_facts() { # repo facts (committed): forge type and merge policy; .forge for self-hosted forges
  local f=.agent-stack.json; [ -f "$f" ] || echo '{}' > "$f"
  jq --arg fg "$FORGE" --arg p "$MERGE" --arg m "$METHOD" '.forge = $fg | .merge = ((.merge // {}) + {policy:$p, method:$m})' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  if api_ok "$FORGE" && ! well_known "$U_HOST" && [ ! -f .forge ]; then
    printf '[default]\nforge-type = %s\nremote = %s\n\n[%s]\ntype = %s\n' "$FORGE" "$SOURCE" "$U_HOST" "$FORGE" > .forge
    info "wrote .forge (forge type for $U_HOST; commit it)"
  fi
  if [ ! -f .claude/rules/forge.md ]; then
    mkdir -p .claude/rules
    cat > .claude/rules/forge.md <<'EOF'
# PRs and merges (agent-repo-access)
- **FORGE-1** In: a push. Do: plain `git push`, never change remotes or git config. Check: exit 0.
- **FORGE-2** In: a PR to open, check or merge. Do: only `agent-forge` (`pr create`, `pr checks N`, `pr land N`: waits for checks, merges). `.merge.policy` `auto`: land on green without asking (TOK-3.8 names the exceptions). Check: green checks, `.merge` in `.agent-stack.json`.
- **FORGE-3** In: `agent-forge` says "merge by hand". Do: tell the owner, do not merge another way. Check: a `TODO` row.
EOF
    info "wrote .claude/rules/forge.md (commit it)"
  fi
}
write_state() {
  mkdir -p "$STATE_DIR"; chmod 700 "$(dirname "$STATE_DIR")" "$STATE_DIR" 2>/dev/null || true
  jq -n --arg dir "$ROOT" --arg r "$SOURCE" --arg h "$U_HOST" --arg p "$U_PATH" --arg fg "$FORGE" --arg a "$ACCESS" \
    --arg k "$([ "$ACCESS" = ssh ] && echo "$KEY_NAME")" --arg t "$TOKEN" --arg u "$USER_OPT" --arg d "$(date -u +%F)" \
    '{repo_dir:$dir, remote:$r, host:$h, path:$p, forge:$fg, access:$a, key:$k, token:$t, user:$u, updated:$d}' > "$(state_file)"
}

cmd_setup() {
  in_repo; pick_source; pick_forge
  local d; d=ssh; [ "$FORGE" = bitbucket ] && d=https
  [ -n "$ACCESS" ] || ACCESS="$(state_get .access)"
  [ -n "$ACCESS" ] || ACCESS="$(ask "Push auth for $U_HOST: ssh (deploy key), https (token) or gh (GitHub login)" "$d")"
  case "$ACCESS" in ssh) setup_ssh; drop_helpers ;; https) setup_https ;; gh) setup_gh; drop_helpers ;; *) die "--access: ssh, https or gh" ;; esac
  setup_api
  local dm=auto; [ "$TOKEN" = "-" ] && dm=none
  [ -n "$MERGE" ] || MERGE="$(jq -r '.merge.policy // empty' .agent-stack.json 2>/dev/null || true)"
  [ -n "$MERGE" ] || MERGE="$(ask "Merge policy: auto (the agent merges on green checks without asking, also when a merge ships), ask (owner merges) or none (push only)" "$dm")"
  [ -n "$METHOD" ] || METHOD="$(jq -r '.merge.method // empty' .agent-stack.json 2>/dev/null || true)"
  [ -n "$METHOD" ] || METHOD=squash
  write_facts; write_state
  info "set up: $FORGE on $U_HOST, push $ACCESS, merge $MERGE ($METHOD)"
  check_one
}

# ---------- check, rotate, remove ----------
check_one() { # prints OK/WARN lines; returns 3 when something needs the owner
  local f r=0 a k t
  f="$(state_file)"; [ -f "$f" ] || { echo "WARN $(pwd): not set up (agent-repo-access setup)"; return 3; }
  SOURCE="$(jq -r .remote "$f")"; a="$(jq -r .access "$f")"; k="$(jq -r .key "$f")"; t="$(jq -r .token "$f")"
  if [ "$a" = ssh ] && ! "$SECRETS" ssh-pub "$k" >/dev/null 2>&1; then echo "WARN $ROOT: deploy key $k missing in the store"; r=3; fi
  if timeout 30 git ls-remote --exit-code "$SOURCE" HEAD >/dev/null 2>&1; then echo "OK   $ROOT: fetch from $SOURCE"
  else echo "WARN $ROOT: fetch from $SOURCE fails (key or token not added on the forge?)"; r=3; fi
  if [ "$(jq -r .forge "$f")" = gerrit ]; then :
  elif timeout 60 git push -q --dry-run "$SOURCE" "HEAD:refs/heads/agent-stack-push-check" >/dev/null 2>&1; then echo "OK   $ROOT: push to $SOURCE (dry run)"
  else echo "WARN $ROOT: push to $SOURCE refused (write access on the key or token?)"; r=3; fi
  case "$t" in -) echo "OK   $ROOT: push only (merge by hand)" ;;
    "") gh auth status >/dev/null 2>&1 && echo "OK   $ROOT: PRs with the gh login" || { echo "WARN $ROOT: gh not logged in"; r=3; } ;;
    *) has_secret "$t" && echo "OK   $ROOT: API token $t stored" || { echo "WARN $ROOT: API token $t missing (agent-secrets set $t)"; r=3; } ;;
  esac
  if git config --local --get-all credential.helper ' git-credential .* --repo-dir ' >/dev/null 2>&1; then echo "WARN $ROOT: an older token helper answers any host (run agent-repo-access setup)"; r=3; fi
  return "$r"
}
cmd_check() {
  local f d r=0
  if [ "$ALL" = 0 ]; then in_repo; check_one; return; fi
  for f in "$STATE_DIR"/*.json; do
    [ -f "$f" ] || continue; d="$(jq -r .repo_dir "$f")"
    if [ ! -e "$d/.git" ]; then echo "WARN $d: repo folder gone (agent-repo-access remove there, or delete $f)"; r=3; continue; fi
    (ROOT="$d"; cd "$d" && check_one) || r=3
  done
  return "$r"
}
cmd_rotate() {
  in_repo; [ -f "$(state_file)" ] || die "not set up here: agent-repo-access setup"
  SOURCE="$(state_get .remote)"; FORGE="$(state_get .forge)"; ACCESS="$(state_get .access)"; parse_url "$(git remote get-url "$SOURCE")"
  case "$ACCESS" in
    ssh) "$SECRETS" ssh-new "$KEY_NAME" --repo --replace >/dev/null; add_deploy_key; info "delete the old deploy key on the forge" ;;
    https) tty_ok || die "rotate needs a terminal"; "$SECRETS" set "$(token_name "$FORGE")" --repo ;;
    gh) info "gh login: rotate with 'gh auth refresh'" ;;
  esac
  check_one || true
}
cmd_remove() {
  in_repo
  git config --local --unset core.sshCommand 2>/dev/null || true
  drop_helpers
  rm -f "$(state_file)"
  info "removed git auth settings and the server record. Left as they are: remotes, .agent-stack.json, .forge, .claude/rules/forge.md."
  info "Store values stay until: agent-secrets rm $KEY_NAME ; agent-secrets rm GH_TOKEN or FORGE_TOKEN. Delete the deploy key on the forge too."
}
