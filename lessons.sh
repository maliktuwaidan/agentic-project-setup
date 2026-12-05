#!/usr/bin/env bash
# agent-lessons: lesson inbox helper (agent-stack v4).
#
#   agent-lessons status               count entries in the project and stack inboxes
#   agent-lessons stack-sync [--repo PATH]
#                                      move stack lessons into the kit repo's LESSONS-INBOX.md,
#                                      commit them on a new branch, and print the push command.
#                                      It never pushes: pushing is your call.
#   agent-lessons push-key [--repo PATH]
#                                      make this server's SSH deploy key for the kit repo (once),
#                                      set the kit clone to push over SSH with it, print the
#                                      public key to add on GitHub with "Allow write access".
set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
STACK_INBOX="$CLAUDE_DIR/agent-stack/lessons-inbox.md"
KIT_PATH_FILE="$CLAUDE_DIR/agent-stack/kit-path"
LIMIT="${AGENT_LESSONS_LIMIT:-15}"
ENTRY_RE='^- [0-9]{4}-[0-9]{2}-[0-9]{2} \|'

count() { if [ -f "$1" ]; then grep -cE "$ENTRY_RE" "$1" || true; else echo 0; fi; }

status() {
  local root proj stack rc=0
  root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  stack="$(count "$STACK_INBOX")"
  printf '%-8s %5s  %s\n' INBOX COUNT PATH
  if [ -n "$root" ]; then
    proj="$(count "$root/docs/lessons/inbox.md")"
    printf '%-8s %5s  %s\n' project "$proj" "$root/docs/lessons/inbox.md"
    [ "$proj" -gt "$LIMIT" ] && { echo "project inbox over $LIMIT: run /retro in this repo"; rc=2; }
  fi
  printf '%-8s %5s  %s\n' stack "$stack" "$STACK_INBOX"
  [ "$stack" -gt 0 ] && echo "stack lessons waiting: run 'agent-lessons stack-sync' (after /retro if you want to drop some first)"
  return $rc
}

stack_sync() {
  local repo="${1:-}" n branch prev host today
  [ -n "$repo" ] || repo="${AGENT_STACK_REPO:-$(cat "$KIT_PATH_FILE" 2>/dev/null || true)}"
  [ -n "$repo" ] && git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || {
    echo "kit repo not found. Clone it, then: agent-lessons stack-sync --repo <path>" >&2; exit 1; }
  n="$(count "$STACK_INBOX")"
  [ "$n" -gt 0 ] || { echo "stack inbox is empty"; exit 0; }
  [ -z "$(git -C "$repo" status --porcelain)" ] || { echo "kit repo has uncommitted changes: commit or stash first" >&2; exit 1; }

  host="$(hostname -s 2>/dev/null || hostname)"; today="$(date +%F)"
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
  if ! git -C "$repo" commit -q -m "docs(lessons): add $n stack lesson(s) from $host"; then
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

push_key() {
  local repo="${1:-}" key="$HOME/.ssh/agent-stack-kit" url slug host
  [ -n "$repo" ] || repo="${AGENT_STACK_REPO:-$(cat "$KIT_PATH_FILE" 2>/dev/null || true)}"
  [ -n "$repo" ] && git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || {
    echo "kit repo not found. Clone it, then: agent-lessons push-key --repo <path>" >&2; exit 1; }
  url="$(git -C "$repo" remote get-url origin)"
  slug="$(printf '%s\n' "$url" | sed -E 's#^(https://github\.com/|git@github\.com:)##; s#\.git$##')"
  [ "$slug" != "$url" ] || { echo "origin is not a GitHub URL: $url" >&2; exit 1; }
  host="$(hostname -s 2>/dev/null || hostname)"
  command -v ssh-keygen >/dev/null || { echo "ssh-keygen not found: install openssh-client" >&2; exit 1; }

  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
  [ -f "$key" ] || ssh-keygen -q -t ed25519 -N '' -C "agent-stack-kit@$host" -f "$key"
  # fetch stays on HTTPS (no key needed); only push uses SSH with this key
  git -C "$repo" remote set-url --push origin "git@github.com:$slug.git"
  git -C "$repo" config core.sshCommand "ssh -i $key -o IdentitiesOnly=yes"

  echo "Add this key at https://github.com/$slug/settings/keys/new"
  echo "Title: $host   Tick: Allow write access"
  echo
  cat "$key.pub"
  echo
  echo "Then test: ssh -i $key -o IdentitiesOnly=yes -T git@github.com   (expects: Hi $slug!)"
}

case "${1:-status}" in
  status) status ;;
  stack-sync) shift; r=""; [ "${1:-}" = "--repo" ] && r="${2:-}"; stack_sync "$r" ;;
  push-key) shift; r=""; [ "${1:-}" = "--repo" ] && r="${2:-}"; push_key "$r" ;;
  -h|--help) sed -n 2,13p "$0" ;;
  *) echo "unknown command: $1" >&2; exit 2 ;;
esac
