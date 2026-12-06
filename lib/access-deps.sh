#!/usr/bin/env bash
# agent-repo-access part: private dependency hosts. One read-only token per host, given to git by a
# credential helper in the global git config, so every tool that runs git (submodules, npm and pip
# git deps, go, cargo) works. Registry tokens (npm, pip index) stay with 'agent-secrets run'.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in repo-access.sh and the other parts

dep_urls() { # git URLs that dependency files point to
  local f
  [ -f .gitmodules ] && git config -f .gitmodules --get-regexp '^submodule\..*\.url$' | awk '{print $2}'
  for f in package.json */package.json; do [ -f "$f" ] && grep -oE '"(git\+)?(https|ssh)://[^"#]+|"git@[^"#]+' "$f" | tr -d '"' | sed 's/^git+//'; done
  for f in requirements*.txt pyproject.toml; do [ -f "$f" ] && grep -oE 'git\+(https|ssh)://[^ "#@]+' "$f" | sed 's/^git+//'; done
  [ -f Cargo.toml ] && grep -oE 'git *= *"[^"]+"' Cargo.toml | sed -E 's/.*"(.*)"/\1/'
  [ -f composer.json ] && jq -r '(.repositories // [])[]? | select(.type == "vcs" or .type == "git") | .url' composer.json 2>/dev/null
  return 0
}
dep_hosts() { # "host scheme" per line; URLs git cannot reach as a host (local paths) are left out
  local u
  while IFS= read -r u; do
    [[ "$u" =~ ^(https?|ssh)://[^/]+/ || "$u" =~ ^[^/@[:space:]]+@[^:/]+: ]] || continue
    parse_url "$u"; [ -z "$U_HOST" ] || printf '%s %s\n' "$U_HOST" "$U_SCHEME"
  done < <(dep_urls) | sort -u
}
host_var() { local h="${1^^}"; printf 'GIT_TOKEN_%s\n' "${h//[^A-Z0-9]/_}"; }

cmd_deps() {
  in_repo
  local found h s chosen=() var user tool gh_git
  found="$(dep_hosts || true)"
  [ -n "$found" ] && printf 'Dependency git hosts found:\n%s\n' "$(sed 's/^/  /' <<<"$found")" >&2
  [ -f .npmrc ] && grep -E 'registry *=' .npmrc >&2 && info "npm registry above: put '//<registry host>/:_authToken=\${NPM_TOKEN}' in .npmrc, then 'agent-secrets set NPM_TOKEN' and 'agent-secrets allow NPM_TOKEN \"npm ci\"'"
  grep -sq '^module ' go.mod && info "Go: for private module hosts also run 'go env -w GOPRIVATE=<host>/<org>'"
  if [ ${#DEP_HOSTS[@]} -gt 0 ]; then chosen=("${DEP_HOSTS[@]}")
  else
    while read -r h s; do
      [ -n "$h" ] || continue
      [ "$s" = ssh ] && info "$h is used over SSH: switch that URL to https:// to use a token, or give it a deploy key"
      ask_yn "Is $h private (needs a read token)?" n && chosen+=("$h")
    done <<<"$found"
  fi
  [ ${#chosen[@]} -gt 0 ] || { info "no private dependency host chosen"; return 0; }
  gh_git="$(git config --global --get-all credential.https://github.com.helper 2>/dev/null | grep -c 'gh auth' || true)"
  for h in "${chosen[@]}"; do
    if [ "$h" = github.com ] && [ "$gh_git" -gt 0 ]; then info "github.com: git already uses the gh login (gh auth setup-git); no extra token"; continue; fi
    var="$(host_var "$h")"; tool="$(forge_of_host "$h")"; user="${USER_OPT:-$(default_user "$tool")}"
    [ -n "$user" ] || user="$(ask "User name that goes with the token on $h" "")"
    [ -n "$user" ] || { info "skip $h: no user name (--user)"; continue; }
    if ! "$SECRETS" list 2>/dev/null | awk '{print $1}' | grep -qx "$var"; then
      tty_ok || { info "no terminal: run 'agent-secrets set $var --global', then 'agent-repo-access deps --dep-host $h'"; continue; }
      info "read-only token for $h (all repos on this server use it)"; "$SECRETS" set "$var" --global || continue
    fi
    git config --global --unset-all "credential.https://$h.helper" 2>/dev/null || true
    git config --global --add "credential.https://$h.helper" ''
    git config --global --add "credential.https://$h.helper" "!$SECRETS git-credential $var --user $user"
    info "git over https://$h now uses $var"
  done
  [ -f .agent-stack.json ] || echo '{}' > .agent-stack.json
  jq --argjson h "$(printf '%s\n' "${chosen[@]}" | jq -R . | jq -sc .)" '.private.deps = (((.private.deps // []) + $h) | unique)' .agent-stack.json > .agent-stack.json.tmp \
    && mv .agent-stack.json.tmp .agent-stack.json
}
