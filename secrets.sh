#!/usr/bin/env bash
# agent-secrets: one encrypted store for the secrets and SSH keys agent sessions use.
# Store: fnox (age backend, more backends possible), always unlocked (decision 32). 'run' puts values
# in the child process only and redacts piped output. No sandbox (decision 31): an agent that looks
# for a value can find it, so 'scan' warns when one shows up in a transcript or shell history.
#
# Owner commands (need a terminal):
#   agent-secrets init                          create the key and store (bootstrap runs it)
#   agent-secrets set NAME [--global|--repo]    store a value (hidden prompt)
#   agent-secrets rm NAME [--global|--repo]     remove a value
#   agent-secrets allow NAME 'CMD' [--global|--repo]   let CMD use NAME (exact, or a glob pattern)
#   agent-secrets revoke NAME 'CMD' [--global|--repo]  remove an allowed command
#
# SSH keys (private key only in the store; ssh-agent serves it; on disk: the .pub only):
#   agent-secrets ssh-new NAME [--global|--repo] [--comment T] [--replace]   new ed25519 key (--replace: rotate)
#   agent-secrets ssh-import NAME FILE [--global|--repo] [--keep]  move a plain key file into the store
#   agent-secrets ssh-pub NAME        print the public key
#   agent-secrets ssh-load NAME       load it into the user's ssh-agent (no time limit)
#   agent-secrets ssh NAME [ARGS]     ssh with only that key; git: core.sshCommand 'agent-secrets ssh NAME'
#
# Agent commands (never print values):
#   agent-secrets run --only NAME[,NAME] -- CMD [ARGS]  CMD must match an allowed command of every NAME
#   agent-secrets list        names and allowed commands (global + this repo)
#   agent-secrets ci-check    CI secret names in .agent-stack.json vs GitHub Actions
#   agent-secrets doctor      key, folders, store and fnox checks
#   agent-secrets scan        warn when a stored value shows up in Claude transcripts or shell history
#
#   agent-secrets git-credential NAME --user U [--repo-dir D]   git credential helper: NAME as the password
#   agent-secrets slug        this repo's store name: host__owner__repo
#
# Scope: --repo (default inside a git repo) or --global (kit tokens, MCP keys, shared values).
set -euo pipefail
shopt -u extglob nocasematch

FNOX_DIR="${FNOX_CONFIG_DIR:-$HOME/.config/fnox}"
SECRETS_DIR="${AGENT_SECRETS_DIR:-$HOME/.config/agent-stack/secrets}"
KEY="$FNOX_DIR/agent-stack-ed25519"   # ed25519 (ssh-keygen): age accepts it as identity and recipient
GLOBAL_CFG="$FNOX_DIR/config.toml"
EMPTY_CFG="$SECRETS_DIR/empty.toml"
ALLOW="$SECRETS_DIR/allow.json"
export FNOX_CONFIG_DIR="$FNOX_DIR"
SELF_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

die()  { printf 'agent-secrets: %s\n' "$*" >&2; exit 1; }
info() { printf 'agent-secrets: %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
need_fnox() { have fnox || die "fnox not found. Run ~/agent-stack/bootstrap.sh"; }
need_tty() { [ -t 0 ] && [ -t 1 ] || die "'$1' is an owner command: run it yourself in a terminal (agents cannot set or allow secrets)"; }
fx() { fnox --no-daemon --no-color "$@"; }

# ---------- scope ----------
repo_root() { git rev-parse --show-toplevel 2>/dev/null || true; }
repo_slug() { # host__owner__repo from origin (all path parts, so GitLab subgroups fit), else local__<dir of the main checkout>
  local root url host path slug common
  root="$(repo_root)"; [ -n "$root" ] || return 1
  url="$(git -C "$root" remote get-url origin 2>/dev/null || true)"
  if [ -n "$url" ]; then
    case "$url" in
      *://*) host="${url#*://}"; host="${host#*@}"; path="${host#*/}"; host="${host%%/*}" ;;
      *@*:*) host="${url#*@}"; path="${host#*:}"; host="${host%%:*}" ;;
      *) host="local"; path="$url" ;;
    esac
    host="${host/:/_}"; path="${path%.git}"; path="${path%/}"
    slug="$host/$path"
  else
    common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"   # a worktree has its own dir name
    case "$common" in */.git) root="${common%/.git}" ;; esac
    slug="local/$(basename "$root")"
  fi
  slug="${slug//\//__}"
  printf '%s\n' "${slug//[^A-Za-z0-9._-]/_}"
}
legacy_slug() { # owner__repo: the name before the host was added (kits before decision 33)
  local url; url="$(git -C "$(repo_root)" remote get-url origin 2>/dev/null || true)"; [ -n "$url" ] || return 1
  url="$(sed -E 's#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#' <<<"$url")"; url="${url//\//__}"
  printf '%s\n' "${url//[^A-Za-z0-9._-]/_}"
}
MIGRATED=0
migrate_slug() { # move an old owner__repo store file, allow entries and .pub folder to the host name, once
  [ "$MIGRATED" = 0 ] || return 0; MIGRATED=1
  local new old; new="$(repo_slug 2>/dev/null)" || return 0; old="$(legacy_slug 2>/dev/null)" || return 0
  [ "$new" != "$old" ] && [ -f "$SECRETS_DIR/repos/$old.toml" ] && [ ! -f "$SECRETS_DIR/repos/$new.toml" ] || return 0
  mv "$SECRETS_DIR/repos/$old.toml" "$SECRETS_DIR/repos/$new.toml"
  if [ -f "$ALLOW" ]; then
    jq --arg o "$old" --arg n "$new" 'if .repos[$o] then .repos[$n] = .repos[$o] | del(.repos[$o]) else . end' "$ALLOW" > "$ALLOW.tmp" \
      && chmod 600 "$ALLOW.tmp" && mv "$ALLOW.tmp" "$ALLOW"
  fi
  [ ! -d "$HOME/.ssh/agent-stack/$old" ] || [ -e "$HOME/.ssh/agent-stack/$new" ] || mv "$HOME/.ssh/agent-stack/$old" "$HOME/.ssh/agent-stack/$new"
  info "moved this repo's secrets from $old to $new (host added to the name)"
}
repo_cfg() { local s; migrate_slug; s="$(repo_slug)" || return 1; printf '%s/repos/%s.toml\n' "$SECRETS_DIR" "$s"; }
# Config used by fnox: always an explicit path, so a fnox.toml inside the repo is never loaded.
run_cfg() { local c; c="$(repo_cfg 2>/dev/null || true)"; if [ -n "$c" ] && [ -f "$c" ]; then printf '%s\n' "$c"; else printf '%s\n' "$EMPTY_CFG"; fi; }

parse_scope() { # sets SCOPE (global|repo) from args; default repo inside a git repo
  SCOPE=""
  local a; for a in "$@"; do case "$a" in --global) SCOPE=global ;; --repo) SCOPE=repo ;; esac; done
  if [ -z "$SCOPE" ]; then
    if [ -n "$(repo_root)" ]; then SCOPE=repo; else SCOPE=global; fi
  fi
  if [ "$SCOPE" = repo ]; then repo_slug >/dev/null || die "--repo needs a git repo (or use --global)"; fi
}
valid_name() { [[ "$1" =~ ^[A-Z_][A-Z0-9_]*$ ]] || die "secret names are env var names: A-Z, 0-9, _ (got '$1')"; }

# ---------- init ----------
cmd_init() {
  need_fnox
  mkdir -p "$FNOX_DIR" "$SECRETS_DIR/repos"
  chmod 700 "$FNOX_DIR" "$SECRETS_DIR" "$SECRETS_DIR/repos" "$(dirname "$SECRETS_DIR")"
  local recipient
  if [ ! -s "$KEY" ]; then
    have ssh-keygen || die "ssh-keygen not found (run ~/agent-stack/install.sh --install-prereqs)"
    (umask 077; ssh-keygen -q -t ed25519 -N '' -C "agent-stack-secrets@$(uname -n)" -f "$KEY")
    info "created key $KEY (back it up offline: without it the stored values are lost)"
  fi
  chmod 600 "$KEY"
  [ -s "$KEY.pub" ] || (umask 077; ssh-keygen -y -f "$KEY" > "$KEY.pub")
  recipient="$(cut -d' ' -f1,2 "$KEY.pub")"
  if [ ! -f "$GLOBAL_CFG" ]; then
    (umask 077; cat > "$GLOBAL_CFG" <<EOF
# agent-stack secrets store (fnox global config). Values are age-encrypted.
# Change with: agent-secrets set|rm NAME --global. Never put plaintext here.
default_provider = "age"
if_missing = "error"
redact_exec = true

[providers.age]
type = "age"
recipients = ["$recipient"]
key_file = "~/.config/fnox/agent-stack-ed25519"
EOF
)
    info "created $GLOBAL_CFG"
  elif ! grep -q "$recipient" "$GLOBAL_CFG"; then
    info "warning: $GLOBAL_CFG does not list this key's recipient; check [providers.age]"
  fi
  chmod 600 "$GLOBAL_CFG"
  [ -f "$EMPTY_CFG" ] || (umask 077; printf '# empty: used when a repo has no secrets file\n' > "$EMPTY_CFG")
  [ -f "$ALLOW" ] || (umask 077; printf '{"global":{},"repos":{}}\n' > "$ALLOW")
  chmod 600 "$EMPTY_CFG" "$ALLOW"
  jq -e 'has("global") and has("repos")' "$ALLOW" >/dev/null || die "$ALLOW is not valid"
}

# ---------- owner: set, rm ----------
cmd_set() {
  local name="${1:-}"; [ -n "$name" ] || die "usage: agent-secrets set NAME [--global|--repo]"
  valid_name "$name"; need_tty set; need_fnox; parse_scope "${@:2}"
  [ -s "$KEY" ] || cmd_init
  local v1 v2 cfg
  read -r -s -p "Value for $name ($SCOPE): " v1; echo
  read -r -s -p "Again: " v2; echo
  [ -n "$v1" ] || die "empty value"
  [ "$v1" = "$v2" ] || die "values differ"
  if [ "$SCOPE" = global ]; then
    printf '%s' "$v1" | fx set -g "$name" --provider age >/dev/null
  else
    cfg="$(repo_cfg)"; mkdir -p "$(dirname "$cfg")"
    [ -f "$cfg" ] || (umask 077; printf '# agent-stack secrets for repo %s\n' "$(repo_slug)" > "$cfg")
    printf '%s' "$v1" | fx -c "$cfg" set "$name" --provider age >/dev/null
    chmod 600 "$cfg"
  fi
  unset v1 v2
  info "stored $name ($SCOPE). Allow commands with: agent-secrets allow $name '<command>' --$SCOPE"
}

cmd_rm() {
  local name="${1:-}"; [ -n "$name" ] || die "usage: agent-secrets rm NAME [--global|--repo]"
  valid_name "$name"; need_tty rm; need_fnox; parse_scope "${@:2}"
  if [ "$SCOPE" = global ]; then fx -c "$EMPTY_CFG" remove -g "$name"
  else fx -c "$(repo_cfg)" remove "$name"; fi
  info "removed $name ($SCOPE). Its allowed commands stay until: agent-secrets revoke"
}

# ---------- owner: allow, revoke ----------
allow_path() { # jq path for NAME in SCOPE
  if [ "$SCOPE" = global ]; then printf '.global[$n]'; else printf '.repos[$r][$n]'; fi
}
cmd_allow() {
  local name="${1:-}" pat="${2:-}"
  [ -n "$name" ] && [ -n "$pat" ] || die "usage: agent-secrets allow NAME 'CMD' [--global|--repo]"
  valid_name "$name"; need_tty allow; parse_scope "${@:3}"
  [ -f "$ALLOW" ] || cmd_init
  local r=""; [ "$SCOPE" = repo ] && r="$(repo_slug)"
  case "$pat" in *'*'*|*'?'*|*'['*) info "note: '$pat' is a pattern; the agent picks the rest of the command. Exact commands are safer." ;; esac
  jq --arg n "$name" --arg r "$r" --arg p "$pat" "$(allow_path) = ((($(allow_path)) // []) + [\$p] | unique)" "$ALLOW" > "$ALLOW.tmp"
  chmod 600 "$ALLOW.tmp"; mv "$ALLOW.tmp" "$ALLOW"
  info "allowed for $name ($SCOPE): $pat"
}
cmd_revoke() {
  local name="${1:-}" pat="${2:-}"
  [ -n "$name" ] && [ -n "$pat" ] || die "usage: agent-secrets revoke NAME 'CMD' [--global|--repo]"
  valid_name "$name"; need_tty revoke; parse_scope "${@:3}"
  local r=""; [ "$SCOPE" = repo ] && r="$(repo_slug)"
  jq --arg n "$name" --arg r "$r" --arg p "$pat" "$(allow_path) = ((($(allow_path)) // []) - [\$p])" "$ALLOW" > "$ALLOW.tmp"
  chmod 600 "$ALLOW.tmp"; mv "$ALLOW.tmp" "$ALLOW"
  info "revoked for $name ($SCOPE): $pat"
}

# ---------- agent: run ----------
allowed_patterns() { # allowed_patterns NAME -> one pattern per line (global + this repo)
  local r; migrate_slug; r="$(repo_slug 2>/dev/null || true)"
  [ -f "$ALLOW" ] || return 0
  jq -r --arg n "$1" --arg r "$r" '((.global[$n] // []) + (if $r == "" then [] else (.repos[$r][$n] // []) end))[]' "$ALLOW"
}
cmd_run() {
  local only="" names=() n p cmd ok
  while [ $# -gt 0 ]; do
    case "$1" in
      --only) only="${only:+$only,}${2:-}"; shift 2 ;;
      --only=*) only="${only:+$only,}${1#--only=}"; shift ;;
      --) shift; break ;;
      *) die "usage: agent-secrets run --only NAME[,NAME] -- CMD [ARGS]" ;;
    esac
  done
  [ -n "$only" ] || die "--only NAME is required: name each secret the command needs"
  [ $# -gt 0 ] || die "no command after --"
  IFS=',' read -r -a names <<<"$only"
  cmd="$*"
  need_fnox
  for n in "${names[@]}"; do
    valid_name "$n"
    ok=0
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      # shellcheck disable=SC2053  # $p is a glob on purpose
      if [[ "$cmd" == $p ]]; then ok=1; break; fi
    done < <(allowed_patterns "$n")
    [ "$ok" = 1 ] || die "'$cmd' is not an allowed command for $n. Ask the owner to run: agent-secrets allow $n '<command>'"
  done
  local fargs=()
  for n in "${names[@]}"; do fargs+=(--only "$n"); done
  exec fnox --no-daemon --no-color --non-interactive -c "$(run_cfg)" exec --redact "${fargs[@]}" -- "$@"
}

# ---------- agent: list, ci-check, doctor ----------
cmd_list() {
  need_fnox
  local r t known=true; r="$(repo_slug 2>/dev/null || true)"
  echo "Secrets (names only; repo: ${r:-none}):"
  t="$(fx -c "$(run_cfg)" list --sources 2>/dev/null)" || { known=false; echo "  (the store could not be read)"; }
  awk 'NF { print "  " $1 "\t" $NF }' <<<"$t"
  echo "Allowed commands:"
  # an allow entry says nothing about a stored value: mark a name the store does not have
  [ -f "$ALLOW" ] && jq -r --arg r "$r" --argjson known "$known" --arg names "$(awk 'NR > 1 && NF { print $1 }' <<<"$t")" '
    ($names | split("\n")) as $have
    | def line: .key as $k | "\($k)\(if $known and .value != [] and ($have | index([$k]) == null) then " (allowed, NOT STORED)" else "" end): \(.value | join(" | "))";
    ((.global | to_entries[] | "  [global] \(line)"),
     (if $r == "" then empty else ((.repos[$r] // {}) | to_entries[] | "  [repo]   \(line)") end))' "$ALLOW"
}

cmd_ci_check() {
  local root want have_names missing=()
  root="$(repo_root)"; [ -n "$root" ] || die "run inside a git repo"
  [ -f "$root/.agent-stack.json" ] || die "no .agent-stack.json: run agent-project-init"
  want="$(jq -r '(.secrets.ci // [])[]' "$root/.agent-stack.json")"
  [ -n "$want" ] || { echo "No CI secret names in .agent-stack.json (.secrets.ci). Nothing to check."; return 0; }
  have gh || die "gh not found"
  have_names="$(gh secret list --json name -q '.[].name' 2>/dev/null)" || die "gh secret list failed (login or repo admin rights?)"
  while IFS= read -r n; do grep -qxF -- "$n" <<<"$have_names" || missing+=("$n"); done <<<"$want"
  if [ ${#missing[@]} -eq 0 ]; then echo "CI secrets: all present"; else
    echo "CI secrets missing on GitHub: ${missing[*]} (owner sets them: gh secret set NAME)"; return 1; fi
}

cmd_doctor() {
  local fail=0
  pass() { printf '  PASS %s\n' "$*"; }
  bad()  { printf '  FAIL %s\n' "$*"; fail=1; }
  mode() { stat -c '%a' "$1" 2>/dev/null; }
  if have fnox; then pass "fnox $(fnox --version 2>/dev/null | awk '{print $2}')"; else bad "fnox not found"; fi
  if [ -s "$KEY" ]; then [ "$(mode "$KEY")" = 600 ] && pass "key 600" || bad "key mode $(mode "$KEY") (want 600)"
  else bad "no key: agent-secrets init"; fi
  for d in "$FNOX_DIR" "$SECRETS_DIR"; do
    [ "$(mode "$d")" = 700 ] && pass "$d 700" || bad "$d mode $(mode "$d") (want 700)"
  done
  if [ -f "$GLOBAL_CFG" ] && grep -q 'type = "age"' "$GLOBAL_CFG"; then pass "store has the age provider"; else bad "store missing: agent-secrets init"; fi
  if jq -e 'has("global") and has("repos")' "$ALLOW" >/dev/null 2>&1; then pass "allow list valid"; else bad "allow list invalid: $ALLOW"; fi
  if have fnox && [ -s "$KEY" ]; then
    if fx --non-interactive -c "$(run_cfg)" check >/dev/null 2>&1; then pass "all stored secrets decrypt"; else bad "some secrets do not decrypt: fnox check (owner)"; fi
  fi
  [ "$fail" = 0 ]
}

# shellcheck source=lib/secrets-keys.sh
. "$SELF_DIR/lib/secrets-keys.sh"

case "${1:-}" in
  init) shift; cmd_init "$@" ;;
  set) shift; cmd_set "$@" ;;
  rm|remove) shift; cmd_rm "$@" ;;
  allow) shift; cmd_allow "$@" ;;
  revoke) shift; cmd_revoke "$@" ;;
  run) shift; cmd_run "$@" ;;
  list|ls) shift; cmd_list ;;
  ci-check) shift; cmd_ci_check ;;
  doctor) shift; cmd_doctor ;;
  scan) shift; cmd_scan ;;
  git-credential) shift; cmd_git_credential "$@" ;;
  slug) migrate_slug; repo_slug || die "not in a git repo" ;;
  ssh-new) shift; cmd_ssh_new "$@" ;;
  ssh-import) shift; cmd_ssh_import "$@" ;;
  ssh-pub) shift; cmd_ssh_pub "$@" ;;
  ssh-load) shift; cmd_ssh_load "$@" ;;
  ssh) shift; cmd_ssh "$@" ;;
  -h|--help|help|"") sed -n 2,30p "$0" ;;
  *) die "unknown command: $1 (see agent-secrets --help)" ;;
esac
