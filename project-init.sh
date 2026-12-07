#!/usr/bin/env bash
# agent-project-init v2: add only the components a repo needs.
#
# Usage (run at the repo root):
#   agent-project-init                 detect, show the plan, ask, then write
#   agent-project-init --yes           no question (for agents, after the user agreed)
#   agent-project-init --dry-run       show the plan only
#   agent-project-init --with fastlane,context7 --without web
#   agent-project-init --forge gitlab    github | gitlab | forgejo | gitea | bitbucket | gerrit | other
#                                      (default: detected, then kept in .agent-stack.json; agent-repo-access sets it too)
#   agent-project-init --drop-old-sandbox   remove an old kit 'sandbox' block from .claude/settings.json
#                                      (only when every value in it is one the kit wrote)
#
# Components:
#   auto-detected: web, api, mobile, container, brands
#   opt-in only:   fastlane, mobsf, context7
#
# Safe to run again: it never overwrites a file and never re-creates a file you deleted. It only adds
# what is missing. Owner keys and paths in .agent-stack.json, --with and --without choices, owner
# entries in .mcp.json, your .claude/settings.json, and your own git hooks are kept.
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
CONTEXT7_V="4.9.6"   # bumped 2026-12-07, 1 day old (owner exception to the 3-day rule)
SD_V="5.8.0"
FASTLANE_V="2.242.0"
MOBSF_V="v4.6.9"

ALL=(web api mobile container brands fastlane mobsf context7)
OPT_IN=(fastlane mobsf context7)

YES=0; DRY=0; WITH=""; WITHOUT=""; FORGE_ARG=""; DROP_SB=0
while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) YES=1 ;;
    --dry-run) DRY=1 ;;
    --drop-old-sandbox) DROP_SB=1 ;;
    --with) WITH="${2:-}"; shift ;;
    --without) WITHOUT="${2:-}"; shift ;;
    --forge) FORGE_ARG="${2:-}"; shift
             case "$FORGE_ARG" in github|gitlab|forgejo|gitea|bitbucket|gerrit|other) ;;
               *) echo "--forge: github, gitlab, forgejo, gitea, bitbucket, gerrit or other" >&2; exit 2 ;; esac ;;
    -h|--help) sed -n 2,20p "$0"; exit 0 ;;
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

# ---------- parts (each file stays under 5,000 tok; installed as a symlink, so resolve the real path) ----------
INIT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/init-plan.sh
. "$INIT_DIR/lib/init-plan.sh"
# shellcheck source=lib/init-core.sh
. "$INIT_DIR/lib/init-core.sh"
# shellcheck source=lib/init-components.sh
. "$INIT_DIR/lib/init-components.sh"
# shellcheck source=lib/init-finish.sh
. "$INIT_DIR/lib/init-finish.sh"
