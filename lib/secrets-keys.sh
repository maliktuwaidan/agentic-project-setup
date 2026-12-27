#!/usr/bin/env bash
# agent-secrets part: SSH keys in the store (served by ssh-agent) and the exposure scan.
# Sourced by secrets.sh; not run on its own.
# shellcheck shell=bash disable=SC2154  # shared helpers and variables live in secrets.sh
#
# SSH keys: the private key lives only in the encrypted store. 'ssh' loads it into one ssh-agent
# per user (socket below, no time limit) and runs ssh with only that key. On disk: the .pub only.
# Exposure scan: stored values are searched (never printed) in Claude transcripts and shell
# history. Warn only: rotate a value that shows up (decision 32).

SSH_SOCK="${AGENT_SSH_SOCK:-$HOME/.local/state/agent-stack/ssh-agent.sock}"
PUB_DIR="$HOME/.ssh/agent-stack"

pub_path() { # pub_path NAME SCOPE -> .pub path (global, or one folder per repo)
  [ "$2" = global ] || migrate_slug
  if [ "$2" = global ]; then printf '%s/global/%s.pub\n' "$PUB_DIR" "$1"
  else printf '%s/%s/%s.pub\n' "$PUB_DIR" "$(repo_slug)" "$1"; fi
}
find_pub() { # find_pub NAME -> the repo .pub if this repo has one, else the global one
  local p; p="$(pub_path "$1" repo 2>/dev/null || true)"
  if [ -n "$p" ] && [ -s "$p" ]; then printf '%s\n' "$p"; return 0; fi
  p="$(pub_path "$1" global)"; [ -s "$p" ] || die "no SSH key $1 here: agent-secrets ssh-new $1"
  printf '%s\n' "$p"
}
store_stdin() { # store_stdin NAME: value from stdin into SCOPE (set by parse_scope)
  local cfg
  [ -s "$KEY" ] || cmd_init
  if [ "$SCOPE" = global ]; then fx set -g "$1" --provider age >/dev/null
  else
    cfg="$(repo_cfg)"; mkdir -p "$(dirname "$cfg")"
    [ -f "$cfg" ] || (umask 077; printf '# agent-stack secrets for repo %s\n' "$(repo_slug)" > "$cfg")
    fx -c "$cfg" set "$1" --provider age >/dev/null; chmod 600 "$cfg"
  fi
}
write_pub() { # write_pub NAME: public key from the private key on stdin
  local p; p="$(pub_path "$1" "$SCOPE")"
  (umask 077; mkdir -p "$(dirname "$p")")
  chmod 700 "$HOME/.ssh" "$PUB_DIR" "$(dirname "$p")" 2>/dev/null || true
  ssh-keygen -y -f /dev/stdin > "$p" || die "not an SSH private key"
  chmod 644 "$p"; printf '%s\n' "$p"
}
flag_val() { # flag_val --name args...: value after --name
  local f="$1"; shift
  while [ $# -gt 0 ]; do [ "$1" = "$f" ] && { printf '%s\n' "${2:-}"; return 0; }; shift; done
}
has_flag() { local f="$1"; shift; local a; for a in "$@"; do [ "$a" = "$f" ] && return 0; done; return 1; }

# ---------- owner: ssh-new, ssh-import ----------
cmd_ssh_new() {
  local name="${1:-}" d c p
  [ -n "$name" ] || die "usage: agent-secrets ssh-new NAME [--global|--repo] [--comment TEXT] [--replace]"
  valid_name "$name"; need_fnox; parse_scope "${@:2}"
  p="$(pub_path "$name" "$SCOPE")"
  [ ! -s "$p" ] || has_flag --replace "$@" || die "$name exists ($p). New key (rotate): add --replace"
  c="$(flag_val --comment "$@")"; [ -n "$c" ] || c="agent-stack-$name@$(uname -n)"
  d="$(umask 077; mktemp -d)"
  [ ! -s "$p" ] || cp "$p" "$d/old.pub"
  ssh-keygen -q -t ed25519 -N '' -C "$c" -f "$d/k" || { rm -rf "$d"; die "ssh-keygen failed"; }
  store_stdin "$name" < "$d/k"
  write_pub "$name" < "$d/k" >/dev/null
  ssh_unload "$d/old.pub" || true   # the old key leaves the agent; remove it on the forge yourself
  rm -rf "$d"
  info "stored SSH key $name ($SCOPE); private key only in the store. Public key:"
  cat "$p"
}
cmd_ssh_import() {
  local name="${1:-}" path="${2:-}"
  [ -n "$name" ] && [ -f "$path" ] || die "usage: agent-secrets ssh-import NAME PRIVATE_KEY_FILE [--global|--repo] [--keep]"
  valid_name "$name"; need_fnox; parse_scope "${@:3}"
  ssh-keygen -y -f "$path" >/dev/null 2>&1 || die "$path is not a private key without a passphrase"
  store_stdin "$name" < "$path"
  write_pub "$name" < "$path" >/dev/null
  if has_flag --keep "$@"; then info "kept $path (plain copy on disk)"
  else rm -f "$path" "$path.pub"; info "removed the plain file $path"; fi
  info "stored SSH key $name ($SCOPE)"
}
cmd_ssh_pub() { local name="${1:-}"; [ -n "$name" ] || die "usage: agent-secrets ssh-pub NAME"; valid_name "$name"; cat "$(find_pub "$name")"; }

# ---------- use: ssh-load, ssh ----------
agent_up() { # one ssh-agent per user at SSH_SOCK; ssh-add -l: 0 or 1 = alive, 2 = no agent
  local rc=0
  SSH_AUTH_SOCK="$SSH_SOCK" ssh-add -l >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 2 ] && return 0
  have ssh-agent || die "ssh-agent not found (openssh client)"
  (umask 077; mkdir -p "$(dirname "$SSH_SOCK")"); rm -f "$SSH_SOCK"
  # it outlives this run: without the closes it keeps the install (7) and update (9) locks, and no later update can start
  ssh-agent -a "$SSH_SOCK" >/dev/null 7>&- 9>&- || die "could not start ssh-agent at $SSH_SOCK"
}
ssh_unload() { [ -s "$1" ] && SSH_AUTH_SOCK="$SSH_SOCK" ssh-add -d "$1" >/dev/null 2>&1; }
cmd_ssh_load() { # load NAME into the agent unless it is there already
  local name="${1:-}" pub
  [ -n "$name" ] || die "usage: agent-secrets ssh-load NAME"
  valid_name "$name"; need_fnox; pub="$(find_pub "$name")"
  agent_up
  SSH_AUTH_SOCK="$SSH_SOCK" ssh-add -L 2>/dev/null | grep -qF "$(cut -d' ' -f1,2 "$pub")" && return 0
  fx --non-interactive -c "$(run_cfg)" get "$name" | SSH_AUTH_SOCK="$SSH_SOCK" ssh-add -q - 2>/dev/null \
    || die "could not load $name into ssh-agent (agent-secrets doctor)"
}
cmd_ssh() { # ssh NAME [ssh args]: for core.sshCommand. Only this key, served by the agent.
  local name="${1:-}" pub
  [ -n "$name" ] || die "usage: agent-secrets ssh NAME [ssh args] (git: core.sshCommand 'agent-secrets ssh NAME')"
  cmd_ssh_load "$name"; pub="$(find_pub "$name")"; shift
  exec ssh -o IdentityAgent="$SSH_SOCK" -o IdentitiesOnly=yes -i "$pub" "$@"
}

# ---------- exposure scan (warn only) ----------
scan_targets() { # Claude config (not plugins: big, and no transcripts), shell history, kit logs, extra paths
  local t c="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  [ -d "$c" ] && find "$c" -mindepth 1 -maxdepth 1 ! -name plugins
  for t in "$HOME/.bash_history" "$HOME/.zsh_history" "$HOME/.local/share/fish/fish_history" \
           "$HOME/.local/state/agent-stack"; do [ -e "$t" ] && printf '%s\n' "$t"; done
  local IFS=:; for t in ${AGENT_SECRETS_SCAN_PATHS:-}; do [ -e "$t" ] && printf '%s\n' "$t"; done
  return 0
}
probe() { # the last longest line of a value, at least 12 chars (short values give false hits).
  # Last, not first: the first lines of every OpenSSH private key are the same for all keys.
  awk '{ sub(/\r$/, ""); if (length($0) >= length(b)) b = $0 } END { if (length(b) >= 12) print b }'
}
cmd_scan() {
  need_fnox
  local cfgs=("$EMPTY_CFG") cfg n src v p hits found=0 short=0 targets=() names=() probes=() i
  for cfg in "$SECRETS_DIR"/repos/*.toml; do [ -f "$cfg" ] && cfgs+=("$cfg"); done
  mapfile -t targets < <(scan_targets | sort -u)
  for cfg in "${cfgs[@]}"; do
    while read -r n src; do
      [ "$cfg" = "$EMPTY_CFG" ] || [ "$src" = "$cfg" ] || continue   # repo files: their own names only
      v="$(fx --non-interactive -c "$cfg" get "$n" 2>/dev/null)" || continue
      p="$(printf '%s\n' "$v" | probe)"; unset v
      if [ -z "$p" ]; then short=$((short + 1)); continue; fi
      names+=("$n ($(basename "$cfg" .toml | sed 's/^empty$/global/'))"); probes+=("$p")
    done < <(fx -c "$cfg" list --sources 2>/dev/null | awk 'NR > 1 { for (i = 2; i <= NF; i++) if ($i ~ /^\//) { print $1, $i; break } }')
  done
  [ ${#probes[@]} -gt 0 ] || { echo "scan: no stored values to look for"; return 0; }
  [ ${#targets[@]} -gt 0 ] || { echo "scan: nothing to scan yet"; return 0; }
  # one pass first; per value only when something matched
  if grep -rqsF -f <(printf '%s\n' "${probes[@]}") "${targets[@]}"; then
    for i in "${!probes[@]}"; do
      hits="$(grep -rlsF -f <(printf '%s\n' "${probes[$i]}") "${targets[@]}" | head -3 | tr '\n' ' ' || true)"
      [ -z "$hits" ] || { echo "WARN ${names[$i]} seen in: $hits(rotate it: agent-secrets set, or ssh-new --replace)"; found=1; }
    done
  fi
  unset probes
  [ "$short" = 0 ] || echo "scan: $short value(s) under 12 chars not checked"
  [ "$found" = 1 ] && return 3
  echo "scan: no stored value found in Claude transcripts or shell history (${#names[@]} checked)"
}

# ---------- git credential helper ----------
# git config credential.https://HOST.helper '!/path/agent-secrets git-credential NAME --user U [--repo-dir D]'
# git adds the action (get, store, erase) last. Only 'get' answers; the token is the password.
cmd_git_credential() {
  local name="${1:-}" user="" dir="" action="${*: -1}" line
  [ $# -ge 2 ] && [ -n "$name" ] || die "usage: agent-secrets git-credential NAME --user U [--repo-dir D] get"
  valid_name "$name"; shift
  while [ $# -gt 1 ]; do
    case "$1" in --user) user="${2:-}"; shift 2 ;; --repo-dir) dir="${2:-}"; shift 2 ;; *) shift ;; esac
  done
  while IFS= read -r line && [ -n "$line" ]; do :; done   # read git's request
  [ "$action" = get ] || return 0
  [ -n "$user" ] || die "git-credential: --user is required"
  [ -z "$dir" ] || cd "$dir" || die "no folder $dir"
  need_fnox
  printf 'username=%s\npassword=%s\n' "$user" "$(fx --non-interactive -c "$(run_cfg)" get "$name")"
}
