#!/usr/bin/env bash
# agent-repo-access: owner command. Sets up one repo on this server for a private git host:
# push auth, PR and merge token, merge policy, private dependencies (decision 33). Any host:
# GitHub, GitLab, Forgejo, Gitea, Bitbucket; others get push only.
#
#   agent-repo-access setup [options]      in the repo: detect the host, set up push and PR access
#   agent-repo-access deps [--dep-host H]  find private dependency hosts, one read token per host
#   agent-repo-access check [--all]        fetch, dry-run push and token checks (verify runs --all)
#   agent-repo-access rotate               new deploy key (or token) for this repo
#   agent-repo-access remove               undo this repo's git auth settings (store values stay)
#
# setup options (each answers one question; with no terminal or --yes the default is used):
#   --source REMOTE        the remote that is the source of truth (default: origin)
#   --forge TYPE           github | gitlab | forgejo | gitea | bitbucket | gerrit | other (default: detected)
#   --access ssh|https|gh  push auth (default: ssh deploy key; bitbucket: https token; gh: the gh login)
#   --user NAME            user name for the HTTPS token (default per forge)
#   --fingerprint SHA256:X trust this SSH host key without a question
#   --merge auto|ask|none  auto: agent-forge merges after green checks (default)
#   --merge-method squash|merge|rebase   (default: squash)
#   --yes                  defaults for every question (tokens still need a terminal)
set -euo pipefail

SELF_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/repos"
SECRETS="${AGENT_SECRETS_BIN:-$(command -v agent-secrets || echo "$HOME/.local/bin/agent-secrets")}"
SOURCE=""; FORGE=""; ACCESS=""; USER_OPT=""; FINGERPRINT=""; MERGE=""; METHOD=""; YES=0; ALL=0; DEP_HOSTS=()

# shellcheck source=lib/access-detect.sh
. "$SELF_DIR/lib/access-detect.sh"
# shellcheck source=lib/access-setup.sh
. "$SELF_DIR/lib/access-setup.sh"
# shellcheck source=lib/access-deps.sh
. "$SELF_DIR/lib/access-deps.sh"

cmd="${1:-}"; [ $# -eq 0 ] || shift
while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="${2:-}"; shift 2 ;;
    --forge) FORGE="${2:-}"; shift 2 ;;
    --access) ACCESS="${2:-}"; shift 2 ;;
    --user) USER_OPT="${2:-}"; shift 2 ;;
    --fingerprint) FINGERPRINT="${2:-}"; shift 2 ;;
    --merge) MERGE="${2:-}"; shift 2 ;;
    --merge-method) METHOD="${2:-}"; shift 2 ;;
    --dep-host) DEP_HOSTS+=("${2:-}"); shift 2 ;;
    --all) ALL=1; shift ;;
    --yes|-y) YES=1; shift ;;
    *) die "unknown option: $1 (agent-repo-access --help)" ;;
  esac
done
case "$FORGE" in ""|github|gitlab|forgejo|gitea|bitbucket|gerrit|other) ;; *) die "--forge: github, gitlab, forgejo, gitea, bitbucket, gerrit or other" ;; esac
case "$ACCESS" in ""|ssh|https|gh) ;; *) die "--access: ssh, https or gh" ;; esac
case "$MERGE" in ""|auto|ask|none) ;; *) die "--merge: auto, ask or none" ;; esac
case "$METHOD" in ""|squash|merge|rebase) ;; *) die "--merge-method: squash, merge or rebase" ;; esac

case "$cmd" in
  setup) cmd_setup ;;
  deps) cmd_deps ;;
  check) cmd_check ;;
  rotate) cmd_rotate ;;
  remove) cmd_remove ;;
  -h|--help|help|"") sed -n 2,23p "$0" ;;
  *) die "unknown command: $cmd (agent-repo-access --help)" ;;
esac
