#!/usr/bin/env bash
# agent-stack installer: clone the kit (new server) or fast-forward it (update), then run bootstrap.
#
# New server:
#   curl -fsSL https://raw.githubusercontent.com/maliktuwaidan/agentic-project-setup/main/install.sh \
#     | bash -s -- --install-prereqs
# Update:
#   ~/agent-stack/install.sh
#
# Flags are passed to bootstrap.sh: --install-prereqs, --no-push-key, --verify.
# Env:
#   AGENT_STACK_DIR       kit folder (default ~/agent-stack)
#   AGENT_STACK_REPO_URL  clone URL (default the GitHub repo below)
#   AGENT_STACK_REF       branch (default main)
#   GH_TOKEN              optional: no prompt for gh login; with repo admin it also adds the deploy key
set -euo pipefail

DIR="${AGENT_STACK_DIR:-$HOME/agent-stack}"
URL="${AGENT_STACK_REPO_URL:-https://github.com/maliktuwaidan/agentic-project-setup.git}"
REF="${AGENT_STACK_REF:-main}"

log() { printf '\033[1;34m[agent-stack]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }

if ! command -v git >/dev/null 2>&1; then
  case " $* " in
    *" --install-prereqs "*) command -v apt-get >/dev/null 2>&1 || die "git missing and no apt-get"
                             sudo apt-get update -y && sudo apt-get install -y git ;;
    *) die "git missing: install it, or run with --install-prereqs" ;;
  esac
fi

if [ -d "$DIR/.git" ]; then
  [ -z "$(git -C "$DIR" status --porcelain)" ] || die "$DIR has local changes: commit or stash them first"
  log "update $DIR ($REF)"
  git -C "$DIR" fetch -q origin "$REF"
  git -C "$DIR" switch -q "$REF"
  git -C "$DIR" merge -q --ff-only "origin/$REF" || die "cannot fast-forward $REF: fix the kit clone by hand"
elif [ -e "$DIR" ]; then
  die "$DIR exists but is not a git clone: move it away first"
else
  log "clone $URL into $DIR"
  git clone -q --branch "$REF" "$URL" "$DIR"
fi
log "kit at $(git -C "$DIR" rev-parse --short HEAD)"

# keep a terminal for prompts (gh device login) even when piped from curl
if [ ! -t 0 ] && { : </dev/tty; } 2>/dev/null; then exec "$DIR/bootstrap.sh" "$@" </dev/tty; fi
exec "$DIR/bootstrap.sh" "$@"
