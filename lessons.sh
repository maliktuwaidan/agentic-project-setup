#!/usr/bin/env bash
# agent-lessons: lesson inbox helper (agent-stack v4).
#
#   agent-lessons status               count entries in the project and stack inboxes, and sessions
#                                      not audited yet (agent-hiccups)
#   agent-lessons stack-sync [--repo PATH] [--force]
#                                      move stack lessons into the kit repo's LESSONS-INBOX.md,
#                                      commit them on a new branch, and print the push command.
#                                      It never pushes: pushing is your call. The kit repo is public:
#                                      it stops when an entry names the project you run it in
#                                      (repo folder, path or origin slug). Move such an entry to that
#                                      repo's docs/lessons/inbox.md (/retro), or send with --force.
#                                      The branch names the server as AGENT_STACK_SERVER, default
#                                      server-<short hash of the hostname>, never the hostname.
#   agent-lessons identity [--repo PATH]
#                                      give the kit clone the public git identity of its GitHub owner
#                                      (noreply address), so no commit there names this server's own
#                                      identity. Runs in every install and stack-sync; one you set in
#                                      the clone yourself stays.
#   agent-lessons push-key [--repo PATH]
#                                      make this server's SSH deploy key for the kit repo (once, in the
#                                      agent-secrets store: SSH_AGENT_STACK_KIT; an old ~/.ssh/agent-stack-kit
#                                      is moved in), set the kit clone to push over SSH with it, add the key
#                                      on GitHub with write access (gh, repo admin) or print it to add.
#   agent-lessons check-push [--repo PATH]
#                                      test SSH auth and a dry-run push to the kit repo
set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
STACK_INBOX="$CLAUDE_DIR/agent-stack/lessons-inbox.md"
KIT_PATH_FILE="$CLAUDE_DIR/agent-stack/kit-path"
LIMIT="${AGENT_LESSONS_LIMIT:-15}"
# [|], not \|: awk -v turns \| into a bare |, which then matches every line
ENTRY_RE='^- [0-9]{4}-[0-9]{2}-[0-9]{2} [|]'

count() { if [ -f "$1" ]; then grep -cE "$ENTRY_RE" "$1" || true; else echo 0; fi; }

status() {
  local root proj stack hic rc=0
  root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  stack="$(count "$STACK_INBOX")"
  printf '%-8s %5s  %s\n' INBOX COUNT PATH
  if [ -n "$root" ]; then
    proj="$(count "$root/docs/lessons/inbox.md")"
    printf '%-8s %5s  %s\n' project "$proj" "$root/docs/lessons/inbox.md"
    [ "$proj" -gt "$LIMIT" ] && { echo "project inbox over $LIMIT: run /retro in this repo"; rc=2; }
  fi
  if [ -n "$root" ] && command -v agent-hiccups >/dev/null 2>&1; then   # sessions with no audit yet (agent-hiccups)
    agent-hiccups scan --project "$root" >/dev/null 2>&1 || true
    hic="$(agent-hiccups pending --project "$root" --count 2>/dev/null || echo 0)"
    printf '%-8s %5s  %s\n' hiccups "$hic" "agent-hiccups pending --project $root"
    [ "${hic:-0}" -gt 0 ] && echo "sessions not audited yet: run /retro in this repo"
  fi
  printf '%-8s %5s  %s\n' stack "$stack" "$STACK_INBOX"
  [ "$stack" -gt 0 ] && echo "stack lessons waiting: run 'agent-lessons stack-sync' (after /retro if you want to drop some first)"
  return $rc
}

slug_of() { # slug_of <git dir>: owner/name from the origin URL, empty when there is none
  git -C "$1" remote get-url origin 2>/dev/null | sed -E 's#^.*[:/]([^/:]+/[^/]+)$#\1#; s#\.git$##' || true
}

public_id() { # public_id <kit repo>: the kit repo is public, and a server's git identity can name a private host
  # Set in the clone, so stack-sync, a later amend or rebase and every worktree use it. One you set there by hand stays.
  local slug url
  [ -z "$(git -C "$1" config --local user.email || true)" ] || return 0
  url="$(git -C "$1" remote get-url origin 2>/dev/null || true)"; slug="$(slug_of "$1")"
  case "$url" in
    https://github.com/*|git@github.com:*)
      git -C "$1" config --local user.name "${slug%%/*}"
      git -C "$1" config --local user.email "${slug%%/*}@users.noreply.github.com" ;;
    *) git -C "$1" config --local user.name agent-stack; git -C "$1" config --local user.email agent-stack@noreply.invalid ;;
  esac
}
leak_check() { # leak_check <kit repo>: the kit repo is public, so a stack entry must not name this project
  local root kit name slug p hits; local -a args=()
  root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$root" ] || return 0
  kit="$(cd "$1" && pwd -P)"; root="$(cd "$root" && pwd -P)"
  [ "$root" != "$kit" ] || return 0
  name="${root##*/}"; slug="$(slug_of "$root")"
  [ -z "$slug" ] || [ "$slug" != "$(slug_of "$kit")" ] || return 0   # another clone of the kit itself
  for p in "$root" "$slug"; do [ -z "$p" ] || args+=(-e "$p"); done
  [ "${#name}" -lt 3 ] || args+=(-e "$name")
  hits="$(awk -v re="$ENTRY_RE" 'p || $0 ~ re {p=1; print}' "$STACK_INBOX" | grep -n -i -w -F "${args[@]}" || true)"
  [ -n "$hits" ] || return 0
  {
    echo "stack entries name this project ($name). The kit repo is public:"
    printf '%s\n' "$hits" | head -5
    echo "These are project lessons: run /retro here to move them to docs/lessons/inbox.md."
    echo "Not about this project (false match)? Send anyway: agent-lessons stack-sync --force"
  } >&2
  return 1
}

stack_sync() {
  local repo="${1:-}" force="${2:-0}" n branch prev host today
  [ -n "$repo" ] || repo="${AGENT_STACK_REPO:-$(cat "$KIT_PATH_FILE" 2>/dev/null || true)}"
  [ -n "$repo" ] && git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || {
    echo "kit repo not found. Clone it, then: agent-lessons stack-sync --repo <path>" >&2; exit 1; }
  n="$(count "$STACK_INBOX")"
  [ "$n" -gt 0 ] || { echo "stack inbox is empty"; exit 0; }
  [ "$force" = 1 ] || leak_check "$repo" || exit 1
  [ -z "$(git -C "$repo" status --porcelain)" ] || { echo "kit repo has uncommitted changes: commit or stash first" >&2; exit 1; }

  # the branch and commit go to a public repo, and a hostname can carry a project or customer name
  host="${AGENT_STACK_SERVER:-server-$(uname -n | cut -d. -f1 | sha256sum | cut -c1-6)}"; today="$(date +%F)"
  branch="lessons/$host-$today"
  git -C "$repo" show-ref --verify --quiet "refs/heads/$branch" && branch="$branch-$(date +%H%M%S)"
  prev="$(git -C "$repo" rev-parse --abbrev-ref HEAD)"

  git -C "$repo" switch -q -c "$branch"
  local out="$repo/LESSONS-INBOX.md"
  [ -f "$out" ] || printf '# Stack lessons inbox\n\nLessons from servers, waiting for triage. Format: the `lesson` skill.\nPromoted entries move to `LESSONS-LOG.md`.\n\n<!-- entries below -->\n' > "$out"
  {
    echo
    echo "<!-- from $host, synced $today -->"
    awk -v re="$ENTRY_RE" 'p || $0 ~ re {p=1; print}' "$STACK_INBOX"
  } >> "$out"
  git -C "$repo" add LESSONS-INBOX.md
  public_id "$repo"   # the environment may not override it
  if ! env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL git -C "$repo" commit -q -m "docs(lessons): add $n stack lesson(s) from $host"; then
    git -C "$repo" switch -q "$prev"; git -C "$repo" branch -q -D "$branch"
    echo "commit failed (see hook output above); nothing changed" >&2; exit 1
  fi
  git -C "$repo" switch -q "$prev"

  # keep the header, drop the synced entries
  awk -v re="$ENTRY_RE" '$0 ~ re {exit} {print}' "$STACK_INBOX" > "$STACK_INBOX.tmp" && mv "$STACK_INBOX.tmp" "$STACK_INBOX"
  echo "committed $n lesson(s) on branch $branch in $repo"
  echo "push and open a pull request:"
  echo "  git -C '$repo' push -u origin '$branch'"
}

KEY_NAME="SSH_AGENT_STACK_KIT"            # in the agent-secrets store (global), served by ssh-agent
OLD_KEY="$HOME/.ssh/agent-stack-kit"      # plain key file of older kits: moved into the store
SECRETS="$(command -v agent-secrets || echo "$HOME/.local/bin/agent-secrets")"

kit_repo() { # kit_repo [path] -> prints the kit clone path or exits
  local repo="${1:-}"
  [ -n "$repo" ] || repo="${AGENT_STACK_REPO:-$(cat "$KIT_PATH_FILE" 2>/dev/null || true)}"
  [ -n "$repo" ] && git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || {
    echo "kit repo not found. Clone it, then pass --repo <path>" >&2; exit 1; }
  printf '%s\n' "$repo"
}

kit_slug() { # kit_slug <repo> -> owner/name from the GitHub origin URL
  local url slug
  url="$(git -C "$1" remote get-url origin)"
  slug="$(printf '%s\n' "$url" | sed -E 's#^(https://github\.com/|git@github\.com:)##; s#\.git$##')"
  [ "$slug" != "$url" ] || { echo "origin is not a GitHub URL: $url" >&2; exit 1; }
  printf '%s\n' "$slug"
}

gh_ok() { command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; }

known_hosts() { # GitHub host keys from the HTTPS meta API, so the first SSH connect is verified
  local kh="$HOME/.ssh/known_hosts" keys
  grep -q '^github\.com ' "$kh" 2>/dev/null && return 0
  command -v gh >/dev/null 2>&1 && keys="$(gh api meta --jq '.ssh_keys[]' 2>/dev/null)" && [ -n "$keys" ] || {
    echo "could not read GitHub host keys; first SSH connect will ask" >&2; return 0; }
  while IFS= read -r k; do printf 'github.com %s\n' "$k"; done <<<"$keys" >> "$kh"
  chmod 600 "$kh"
}

push_key() {
  local repo slug host pub
  repo="$(kit_repo "${1:-}")"; slug="$(kit_slug "$repo")"
  host="$(uname -n)"; host="${host%%.*}"
  [ -x "$SECRETS" ] || { echo "agent-secrets not found: run ~/agent-stack/bootstrap.sh" >&2; exit 1; }

  if ! "$SECRETS" ssh-pub "$KEY_NAME" >/dev/null 2>&1; then
    if [ -f "$OLD_KEY" ]; then "$SECRETS" ssh-import "$KEY_NAME" "$OLD_KEY" --global
    else "$SECRETS" ssh-new "$KEY_NAME" --global --comment "agent-stack-kit@$host" >/dev/null; fi
  fi
  known_hosts
  # fetch stays on HTTPS (no key needed); only push uses SSH, with the key served by ssh-agent
  git -C "$repo" remote set-url --push origin "git@github.com:$slug.git"
  git -C "$repo" config core.sshCommand "$SECRETS ssh $KEY_NAME"

  pub="$("$SECRETS" ssh-pub "$KEY_NAME" | cut -d' ' -f1,2)"
  if gh_ok && grep -qxF "$pub" <<<"$(gh api "repos/$slug/keys" --jq '.[].key' 2>/dev/null)"; then
    echo "deploy key already on GitHub ($slug)"
  elif gh_ok && gh api -X POST "repos/$slug/keys" -f title="agent-stack $host" -f key="$pub" -F read_only=false >/dev/null 2>&1; then
    echo "deploy key added on GitHub ($slug, write access, title 'agent-stack $host')"
  else
    echo "Add this key by hand (gh is not logged in, or not admin on $slug):"
    echo "  https://github.com/$slug/settings/keys/new"
    echo "  Title: agent-stack $host   Tick: Allow write access"
    echo "  $("$SECRETS" ssh-pub "$KEY_NAME")"
    echo "Then run: agent-lessons check-push"
    return 3
  fi
  check_push "$repo"
}

check_push() { # SSH auth + dry-run push of a throwaway ref; sends nothing
  local repo out
  repo="$(kit_repo "${1:-}")"
  "$SECRETS" ssh-pub "$KEY_NAME" >/dev/null 2>&1 || { echo "no deploy key: run agent-lessons push-key" >&2; return 1; }
  out="$("$SECRETS" ssh "$KEY_NAME" -o BatchMode=yes -T git@github.com 2>&1 || true)"
  grep -q "successfully authenticated" <<<"$out" || { echo "SSH auth failed: $out" >&2; return 1; }
  git -C "$repo" push -q --dry-run origin "HEAD:refs/heads/agent-stack-push-check" >/dev/null 2>&1 \
    || { echo "SSH works but push is refused: tick 'Allow write access' on the deploy key" >&2; return 1; }
  echo "push to kit repo OK"
}

case "${1:-status}" in
  status) status ;;
  stack-sync) shift; r=""; f=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --repo) r="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
        --force) f=1; shift ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
      esac
    done
    stack_sync "$r" "$f" ;;
  push-key) shift; r=""; [ "${1:-}" = "--repo" ] && r="${2:-}"; push_key "$r" ;;
  identity) shift; r=""; [ "${1:-}" = "--repo" ] && r="${2:-}"; r="$(kit_repo "$r")"; public_id "$r"
    echo "kit clone commits as: $(git -C "$r" config user.name) <$(git -C "$r" config user.email)>" ;;
  check-push) shift; r=""; [ "${1:-}" = "--repo" ] && r="${2:-}"; check_push "$r" ;;
  -h|--help) sed -n '2,/^set -euo/{/^set -euo/!p}' "$0" ;;
  *) echo "unknown command: $1" >&2; exit 2 ;;
esac
