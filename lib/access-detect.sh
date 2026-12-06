#!/usr/bin/env bash
# agent-repo-access part: helpers, remote URL parsing, forge detection, SSH host key trust.
# Sourced by repo-access.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in repo-access.sh and the other parts

die()  { printf 'agent-repo-access: %s\n' "$*" >&2; exit 1; }
info() { printf 'agent-repo-access: %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
tty_ok() { [ -t 0 ] && [ -t 1 ]; }
asking() { [ "$YES" = 0 ] && tty_ok; }
ask() { # ask QUESTION DEFAULT -> answer; the default without a terminal or with --yes
  local a=""
  if asking; then read -r -p "$1 [$2]: " a || true; fi
  printf '%s\n' "${a:-$2}"
}
ask_yn() { local a; a="$(ask "$1 (y/n)" "$2")"; case "$a" in y|Y|yes) return 0 ;; *) return 1 ;; esac; }

# ---------- remote URL ----------
parse_url() { # parse_url URL -> U_SCHEME (ssh|https|http|file) U_USER U_HOST U_PORT U_PATH (no .git, no slashes at the ends)
  local u="$1" rest
  U_USER=""; U_PORT=""
  case "$u" in
    ssh://*|git+ssh://*) U_SCHEME=ssh; rest="${u#*://}" ;;
    https://*) U_SCHEME=https; rest="${u#https://}" ;;
    http://*) U_SCHEME=http; rest="${u#http://}" ;;
    file://*|/*|./*|../*) U_SCHEME="file"; U_HOST=""; U_PATH="$u"; return 0 ;;
    *@*:*) U_SCHEME=ssh; U_USER="${u%%@*}"; rest="${u#*@}"; U_HOST="${rest%%:*}"; U_PATH="${rest#*:}"
           U_PATH="${U_PATH%.git}"; U_PATH="${U_PATH#/}"; U_PATH="${U_PATH%/}"; return 0 ;;
    *) die "cannot read the remote URL: $u" ;;
  esac
  case "$rest" in *@*) U_USER="${rest%%@*}"; rest="${rest#*@}" ;; esac
  U_HOST="${rest%%/*}"; U_PATH="${rest#*/}"
  case "$U_HOST" in *:*) U_PORT="${U_HOST#*:}"; U_HOST="${U_HOST%%:*}" ;; esac
  U_PATH="${U_PATH%.git}"; U_PATH="${U_PATH%/}"
}
ssh_url() { # git@host:path.git, or ssh://git@host:port/path.git for a non-standard SSH port
  if [ "$U_SCHEME" = ssh ] && [ -n "$U_PORT" ] && [ "$U_PORT" != 22 ]; then
    printf 'ssh://%s@%s:%s/%s.git\n' "${U_USER:-git}" "$U_HOST" "$U_PORT" "$U_PATH"
  elif [ "$U_SCHEME" = ssh ]; then printf '%s@%s:%s.git\n' "${U_USER:-git}" "$U_HOST" "$U_PATH"
  else printf 'git@%s:%s.git\n' "$U_HOST" "$U_PATH"; fi   # from an HTTPS URL: its user is not the SSH user
}
https_url() { printf 'https://%s/%s.git\n' "$U_HOST" "$U_PATH"; }

# ---------- forge type ----------
probe_forge() { # probe_forge HOST: unauthenticated API probes over HTTPS
  local b="https://$1" c
  [ "${AGENT_ACCESS_PROBE:-1}" = 1 ] && have curl || { echo other; return 0; }
  if curl -fsS -m 10 "$b/api/forgejo/v1/version" >/dev/null 2>&1; then echo forgejo; return 0; fi
  if curl -fsS -m 10 "$b/api/v1/version" 2>/dev/null | grep -q '"version"'; then echo gitea; return 0; fi
  c="$(curl -s -o /dev/null -w '%{http_code}' -m 10 "$b/api/v4/version" 2>/dev/null || true)"
  case "$c" in 200|401) echo gitlab; return 0 ;; esac
  if curl -fsS -m 10 "$b/api/v3/meta" 2>/dev/null | grep -q verifiable_password_authentication; then echo github; return 0; fi
  echo other
}
forge_of_host() {
  case "$1" in
    github.com) echo github ;; gitlab.com) echo gitlab ;; codeberg.org) echo forgejo ;;
    bitbucket.org) echo bitbucket ;; *) probe_forge "$1" ;;
  esac
}
well_known() { case "$1" in github.com|gitlab.com|codeberg.org|bitbucket.org) return 0 ;; *) return 1 ;; esac; }
use_gh() { [ "$1" = github ] && [ "${2:-$U_HOST}" = github.com ]; }   # GitHub Enterprise goes through forge
token_name() { use_gh "$@" && echo GH_TOKEN || echo FORGE_TOKEN; }      # gh reads GH_TOKEN, forge FORGE_TOKEN
token_tool() { use_gh "$@" && echo gh || echo forge; }
default_user() { # HTTPS user name that goes with a token
  case "$1" in github) echo x-access-token ;; gitlab) echo oauth2 ;; bitbucket) echo x-token-auth ;; *) echo "" ;; esac
}
key_page() { # where the owner adds a deploy key by hand
  case "$1" in
    github) echo "https://$U_HOST/$U_PATH/settings/keys/new" ;;
    gitlab) echo "https://$U_HOST/$U_PATH/-/settings/repository (Deploy keys)" ;;
    forgejo|gitea) echo "https://$U_HOST/$U_PATH/settings/keys" ;;
    *) echo "your forge's deploy key page for $U_PATH" ;;
  esac
}
api_ok() { case "$1" in github|gitlab|forgejo|gitea|bitbucket) return 0 ;; *) return 1 ;; esac; }

# ---------- SSH host key ----------
# GitHub: keys from the HTTPS meta API. GitLab.com: fingerprints published in the GitLab docs
# (checked 2026-12-07). Other hosts: ssh-keyscan, then the owner confirms a fingerprint once.
GITLAB_COM_FP="SHA256:eUXGGm1YGsMAS7vkcx6JOJdOGHPem5gQp4taiCfCLB8 SHA256:HbW3g8zUjNSksFbqTiUWPWg2Bq1x8xdGUrliXFzSnUw SHA256:ROQFvPThGrW4RuWLoL9tq9I9zJ42fK4XywyRtbOz/EQ"
trust_host() { # trust_host HOST PORT
  local h="$1" p="${2:-22}" kh="$HOME/.ssh/known_hosts" name keys fps f ok=0
  name="$h"; [ "$p" = 22 ] || name="[$h]:$p"
  mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"; touch "$kh"; chmod 600 "$kh"
  ssh-keygen -F "$name" -f "$kh" >/dev/null 2>&1 && return 0
  if [ "$h" = github.com ]; then
    keys="$(curl -fsS -m 15 https://api.github.com/meta | jq -r '.ssh_keys[]' 2>/dev/null)" || die "could not read GitHub host keys"
    while IFS= read -r k; do printf 'github.com %s\n' "$k"; done <<<"$keys" >> "$kh"
    info "trusted github.com host keys (GitHub meta API)"; return 0
  fi
  have ssh-keyscan || die "ssh-keyscan not found (openssh client)"
  keys="$(ssh-keyscan -T 10 -p "$p" "$h" 2>/dev/null | grep -v '^#' || true)"
  [ -n "$keys" ] || die "no SSH host key from $name (host down, or SSH on another port?)"
  fps="$(ssh-keygen -lf - <<<"$keys" | awk '{print $2}')"
  if [ "$h" = gitlab.com ]; then for f in $fps; do case " $GITLAB_COM_FP " in *" $f "*) ok=1 ;; esac; done
    [ "$ok" = 1 ] || die "gitlab.com host key does not match the published fingerprints: stop and check"
  elif [ -n "$FINGERPRINT" ]; then grep -qxF -- "$FINGERPRINT" <<<"$fps" || die "no host key of $name matches $FINGERPRINT"
  else
    printf 'SSH host key fingerprints of %s:\n%s\n' "$name" "$fps" >&2
    tty_ok || die "no terminal to confirm the host key: pass --fingerprint SHA256:... (from your forge admin)"
    ask_yn "Do these match what your forge admin publishes?" n || die "host key not trusted"
  fi
  printf '%s\n' "$keys" >> "$kh"; info "trusted the SSH host key of $name"
}

# ---------- state (server) and repo facts ----------
repo_slug() { "$SECRETS" slug; }
state_file() { printf '%s/%s.json\n' "$STATE_DIR" "$(repo_slug)"; }
state_get() { local f; f="$(state_file)"; [ -f "$f" ] && jq -r "$1 // empty" "$f" || true; }
has_secret() { "$SECRETS" list 2>/dev/null | awk '{print $1}' | grep -qx "$1"; }
