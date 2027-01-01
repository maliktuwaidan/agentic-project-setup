#!/usr/bin/env bash
# agent-forge: PRs, checks and merges on any forge, for agent sessions (decision 33).
# github.com: gh. GitLab, Forgejo, Gitea, Bitbucket, GitHub Enterprise: forge (pinned by the kit).
# The API token comes from the agent-secrets store ('agent-repo-access setup' puts it there).
# Gerrit and unknown hosts: push only, unless .agent-stack.json has .merge.command.
#
#   agent-forge pr create [--title T] [--body B] [--base B] [--head H]
#   agent-forge pr view [N] | pr list | pr checks N     (checks exit: 0 green, 1 failed or none reported, 8 pending)
#   agent-forge pr head N    one JSON line: branch, sha, base, state (open, closed, merged), fork
#   agent-forge pr merge N   only when checks are green and docs/project/ is filled in (prepared repos); follows .merge.policy (auto|ask|none) and .merge.method
#   agent-forge pr land N    the ship tail in one call: wait for checks (AGENT_FORGE_LAND_TIMEOUT, 2700 s; for the
#                            first one to be reported AGENT_FORGE_FIRST_CHECK, 120 s), then merge N;
#                            one land per PR at a time; on github.com warns on a PR with no review and reports the cleanup left
#                            AGENT_FORGE_HEAD=<sha>: merge only that commit (github.com only; agent-auto sets it)
#   agent-forge ci           CI runs
#   agent-forge remote       the git remote this repo was set up with (agent-auto fetches from it)
set -euo pipefail

die() { printf 'agent-forge: %s\n' "$*" >&2; exit 1; }
SECRETS="${AGENT_SECRETS_BIN:-$(command -v agent-secrets || echo "$HOME/.local/bin/agent-secrets")}"
STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/repos"

case "${1:-}" in -h|--help|help|"") sed -n 2,16p "$0"; exit 0 ;; esac
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "run it inside a git repo"
cd "$ROOT" || exit 1
SLUG="$("$SECRETS" slug)"; STATE="$STATE_DIR/$SLUG.json"
[ -f "$STATE" ] || die "this repo is not set up: the owner runs 'agent-repo-access setup' here"
FORGE="$(jq -r .forge "$STATE")"; HOST="$(jq -r .host "$STATE")"; REMOTE="$(jq -r .remote "$STATE")"; TOKEN="$(jq -r .token "$STATE")"
fact() { jq -r "$1 // empty" .agent-stack.json 2>/dev/null || true; }
POLICY="$(fact .merge.policy)"; POLICY="${POLICY:-auto}"
METHOD="$(fact .merge.method)"; METHOD="${METHOD:-squash}"
CUSTOM="$(fact .merge.command)"

TOOL=none
case "$FORGE" in
  github) if [ "$HOST" = github.com ]; then TOOL=gh; else TOOL=forge; fi ;;
  gitlab|forgejo|gitea|bitbucket) TOOL=forge ;;
esac

tool() { # tool ARGS: gh or forge, with the token from the store
  [ "$TOOL" != none ] && [ "$TOKEN" != "-" ] || die "push only on $HOST: open and merge the PR by hand (agent-repo-access setup stores an API token)"
  if [ "$TOOL" = gh ]; then
    if [ -z "$TOKEN" ]; then gh "$@"; else "$SECRETS" run --only "$TOKEN" -- gh "$@"; fi
  else
    command -v forge >/dev/null || die "forge not installed: owner runs ~/agent-stack/install.sh --private-repos"
    "$SECRETS" run --only "$TOKEN" -- forge --forge-type "$FORGE" --remote "$REMOTE" "$@"
  fi
}

checks() { # checks N: gh's exit codes on every forge; the forge CLI exits 0 when a PR has no check at all, which is not green
  if [ "$TOOL" != forge ]; then tool pr checks "$@"; return; fi
  local out rc=0
  out="$(tool --output plain pr checks "$@")" || rc=$?
  [ -z "$out" ] || printf '%s\n' "$out"
  [ "$rc" = 0 ] && [ -z "$out" ] || return "$rc"
  echo "no checks reported on PR ${1:-}" >&2; return 1
}

docs_gate() { # PR $1 is held while its own commit lacks a project doc (decision 74); only in a repo agent-project-init prepared
  # the kit's copy of the check, so it also holds in a repo with no docs workflow yet, on every forge
  local n="$1" head sha br said chk="${AGENT_TEMPLATE:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/templates/product-brand-project}/scripts/check-docs.sh"
  jq -e .components .agent-stack.json >/dev/null 2>&1 || return 0
  [ -f "$chk" ] || die "the project docs check is not installed ($chk): the owner runs ~/agent-stack/install.sh"
  head="$(head_of "$n")" || die "cannot read which commit PR $n holds, so its project docs are not checked: try again"
  sha="$(jq -r .sha <<<"$head")"; br="$(jq -r .branch <<<"$head")"
  git cat-file -e "$sha^{commit}" 2>/dev/null || git fetch -q "$REMOTE" "$sha" 2>/dev/null || git fetch -q "$REMOTE" "refs/heads/$br" 2>/dev/null || true
  git cat-file -e "$sha^{commit}" 2>/dev/null || die "cannot fetch commit $sha of PR $n, so its project docs are not checked: fetch its branch, then try again"
  said="$(sh "$chk" --ref "$sha" 2>&1)" || die "PR $n is held, its project docs are not complete. Fill them in on this branch, push, try again:
$said"
}

merge() {
  local n="${1:-}" rc=0
  [[ "$n" =~ ^[0-9]+$ ]] || die "usage: agent-forge pr merge N"
  case "$POLICY" in
    none) die "merge policy 'none' (.agent-stack.json): push only, the owner merges PR $n by hand" ;;
    ask) die "merge policy 'ask' (.agent-stack.json): the owner merges PR $n; tell them it is ready" ;;
  esac
  docs_gate "$n"
  checks "$n" >/dev/null 2>&1 || rc=$?
  case "$rc" in
    0) ;;
    8) die "checks on PR $n are still pending: wait, then run 'agent-forge pr merge $n' again" ;;
    *) die "checks on PR $n failed, or none were reported: fix them first (agent-forge pr checks $n)" ;;
  esac
  if [ -n "$CUSTOM" ]; then sh -c "$CUSTOM" agent-forge "$n"; return; fi
  if [ "$TOOL" = gh ]; then tool pr merge "$n" "--$METHOD" --delete-branch ${AGENT_FORGE_HEAD:+--match-head-commit "$AGENT_FORGE_HEAD"} || refused "$n"
  else tool pr merge "$n" --method "$METHOD" --delete-branch; fi
}

refused() { # gh refused the merge of PR $1: name unresolved review threads, else keep gh's message and exit code
  local rc=$? k q='query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){reviewThreads(first:100){nodes{isResolved}}}}}'
  k="$(tool api graphql -F o='{owner}' -F r='{repo}' -F n="$1" -f query="$q" 2>/dev/null \
    | jq '[.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved | not)] | length' 2>/dev/null)" || k=0
  [ "${k:-0}" = 0 ] || die "PR $1 has $k unresolved review thread(s); the base branch requires resolved conversations: reply with the fix and resolve them, then land again"
  exit "$rc"
}

reviews() { # reviews plus comments on PR $1; empty when unknown
  # shortcut: github.com (gh) only, the pinned forge CLI has no review count; add it there when it gets one
  [ "$TOOL" = gh ] && tool pr view "$1" --json reviews,comments --jq '(.reviews | length) + (.comments | length)' 2>/dev/null || true
}

head_of() { # what PR $1 would merge now, in one form for every forge
  [[ "${1:-}" =~ ^[0-9]+$ ]] || die "usage: agent-forge pr head N"
  if [ "$TOOL" = gh ]; then
    tool pr view "$1" --json headRefName,headRefOid,baseRefName,state,isCrossRepository \
      | jq -ce '{branch: .headRefName, sha: .headRefOid, base: .baseRefName, state: (.state | ascii_downcase), fork: .isCrossRepository}'
  else
    tool --output json pr view "$1" \
      | jq -ce '{branch: (.head.ref | sub("^refs/heads/"; "")), sha: .head.sha, base: (.base.ref | sub("^refs/heads/"; "")), state: (if .merged then "merged" else .state end), fork: (.head.fork != null)}'
  fi
}

head_branch() { # the PR's branch as the forge says it; empty when unknown or in a fork (no cleanup report then)
  # shortcut: gh only; the current worktree's branch may belong to another PR, so it is never guessed
  [ "$TOOL" = gh ] && tool pr view "$1" --json headRefName,isCrossRepository --jq 'select(.isCrossRepository | not) | .headRefName' 2>/dev/null || true
}

conflicts() { # conflicts N [ASKS]: true when the forge says PR N conflicts with its base; such a PR gets no CI run
  # shortcut: gh only, like reviews; still unknown after ASKS (3) asks (the forge works it out after a push) counts as no conflict
  local state i
  [ "$TOOL" = gh ] || return 1
  for ((i = ${2:-3}; i > 0; i--)); do
    state="$(tool pr view "$1" --json mergeable --jq .mergeable 2>/dev/null)" || return 1
    [ "$state" = UNKNOWN ] && [ "$i" -gt 1 ] || break
    sleep "${AGENT_FORGE_ASK:-5}"
  done
  [ "$state" = CONFLICTING ]
}

cleanup() { # cleanup N BRANCH: what the merge left of the branch, as exact commands, so nobody removes twice
  local n="$1" br="$2" main wt g q rc=0 gone=() left=() note=""
  [ -n "$br" ] || return 0
  main="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
  g="git -C $(printf '%q' "$main")" q="$(printf '%q' "$br")"   # the lines get pasted into a shell; the forge names the branch
  wt="$(git worktree list --porcelain | awk -v b="branch refs/heads/$br" '/^worktree /{w=substr($0,10)} $0==b{print w}')"
  if [ -z "$wt" ]; then gone+=(worktree); elif [ "$wt" != "$main" ]; then left+=("$g worktree remove $(printf '%q' "$wt")"); fi
  if git show-ref --verify -q "refs/heads/$br"; then left+=("$g branch -D $q"); else gone+=("local branch"); fi
  git ls-remote --exit-code --heads "$REMOTE" "refs/heads/$br" >/dev/null 2>&1 || rc=$?
  case "$rc" in
    0) left+=("$g push $REMOTE --delete -- $q") ;;
    2) gone+=("remote branch") ;;
    *) note="remote branch $q on $REMOTE: not checked (git ls-remote failed)" ;;
  esac
  if [ "${#left[@]}" = 0 ]; then
    g="${gone[*]}"; g="${g// local/, local}"; g="${g// remote/, remote}"; g="${g#, }"
    printf 'agent-forge: cleanup after PR %s: %s gone\n' "$n" "$(sed 's/\(.*\), /\1 and /' <<<"$g")"
  else
    printf 'agent-forge: cleanup left after PR %s, run from outside the worktree, in this order:\n' "$n"; printf '  %s\n' "${left[@]}"
  fi
  [ -z "$note" ] || printf '  %s\n' "$note"
}

land() { # one land per PR; wait while checks are pending, stop at the first failure, then merge (merge checks again)
  local n="${1:-}" limit="${AGENT_FORGE_LAND_TIMEOUT:-2700}" step="${AGENT_FORGE_POLL:-20}" waited=0 rc br lock
  local first="${AGENT_FORGE_FIRST_CHECK:-120}" none="" said
  [[ "$n" =~ ^[0-9]+$ ]] || die "usage: agent-forge pr land N"
  case "$POLICY" in none|ask) merge "$n" ;; esac
  lock="${XDG_STATE_HOME:-$HOME/.local/state}/agent-stack/land"; mkdir -p "$lock"
  exec 9>"$lock/$SLUG-$n.lock"
  flock -n 9 || die "a land for PR $n is already running (another session or call): wait for its result, do not start a second"
  docs_gate "$n"   # before the wait; merge asks again, a push can change the answer
  [ "$(reviews "$n")" != 0 ] || printf 'agent-forge: warning: no review on PR %s; a hook, guard or settings change needs one before land\n' "$n" >&2
  br="$(head_branch "$n")"
  while :; do
    rc=0; said="$(checks "$n" 2>&1 >/dev/null)" || rc=$?   # stderr only: a check's own name is on stdout
    case "$rc" in
      0) [ -n "$none" ] || break
         none=""; sleep "$step" ;;   # the first green can be a fast app check, before the CI run exists: ask once more
      8) none=""   # another PR can land meanwhile: read the merge state each round, once, the next round asks again
         ! conflicts "$n" 1 || die "PR $n conflicts with its base: merge the base in, push, land again"
         [ "$waited" -ge "$limit" ] && die "checks on PR $n still pending after ${waited}s: run 'agent-forge pr land $n' again later"
         sleep "$step"; waited=$((waited + step)) ;;
      *) ! conflicts "$n" || die "PR $n conflicts with its base: merge the base in, push, land again"
         if grep -q 'no checks reported' <<<"$said"; then   # the CI run is created some seconds after a push
           none="${none:-$SECONDS}"
           [ $((SECONDS - none)) -lt "$first" ] || die "no check was reported on PR $n within $first s: see that its CI runs on this branch, then land again (agent-forge pr checks $n)"
           sleep "${AGENT_FORGE_ASK:-5}"; continue
         fi
         die "checks on PR $n failed, or none were reported: fix them first (agent-forge pr checks $n)" ;;
    esac
  done
  merge "$n"
  cleanup "$n" "$br"
}

case "$1" in
  pr)
    sub="${2:-}"; shift 2 || die "usage: agent-forge pr create|view|list|checks|head|merge|land"
    case "$sub" in
      create|view|list) tool pr "$sub" "$@" ;;
      checks) checks "$@" ;;
      merge) merge "$@" ;;
      land) land "$@" ;;
      head) head_of "$@" ;;
      *) die "agent-forge pr: create, view, list, checks, head, merge or land" ;;
    esac ;;
  ci) shift; if [ "$TOOL" = gh ]; then tool run list "$@"; else tool ci list "$@"; fi ;;
  remote) printf '%s\n' "$REMOTE" ;;
  *) die "unknown command: $1 (agent-forge --help)" ;;
esac
