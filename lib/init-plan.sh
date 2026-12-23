#!/usr/bin/env bash
# agent-project-init part: detection, overrides, release type, plan, writers. Sourced by project-init.sh in order; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in project-init.sh and the earlier parts

# ---------- detection ----------
declare -A ON WHY
for c in "${ALL[@]}"; do ON[$c]=0; WHY[$c]=""; done
WEB_DIR=""; OPENAPI=""; DOCKERFILE=""; BACKEND=""; BRANDS=()

pkg_files() { find . -maxdepth 3 -name package.json -not -path '*/node_modules/*' 2>/dev/null | sort; }
pkg_has() { # pkg_has <file> <dep>...
  local f="$1"; shift
  local d; for d in "$@"; do
    jq -e --arg d "$d" '((.dependencies // {}) + (.devDependencies // {})) | has($d)' "$f" >/dev/null 2>&1 && return 0
  done
  return 1
}

WEB_DEPS=(react next vue nuxt svelte @sveltejs/kit astro @angular/core vite solid-js @remix-run/react preact lit)
MOBILE_DEPS=(react-native expo)
BACKEND_DEPS=(express fastify @nestjs/core hono koa @hapi/hapi)

while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -z "$WEB_DIR" ] && pkg_has "$f" "${WEB_DEPS[@]}" && ! pkg_has "$f" "${MOBILE_DEPS[@]}"; then
    WEB_DIR="$(dirname "$f")"; ON[web]=1; WHY[web]="web framework in $f"
  fi
  if pkg_has "$f" "${MOBILE_DEPS[@]}"; then ON[mobile]=1; WHY[mobile]="react-native/expo in $f"; fi
  if pkg_has "$f" "${BACKEND_DEPS[@]}"; then BACKEND="node server in $f"; fi
done < <(pkg_files)

if [ "${ON[web]}" = 0 ]; then
  for p in index.html public/index.html src/index.html; do
    [ -f "$p" ] && { ON[web]=1; WEB_DIR="."; WHY[web]="$p"; break; }
  done
fi
[ "${ON[web]}" = 0 ] && grep -q '{:phoenix,' mix.exs 2>/dev/null && { ON[web]=1; WEB_DIR="."; WHY[web]="phoenix in mix.exs"; }
[ -f pubspec.yaml ] && { ON[mobile]=1; WHY[mobile]="pubspec.yaml (Flutter)"; }
compgen -G "android/build.gradle*" >/dev/null && { ON[mobile]=1; WHY[mobile]="android/ project"; }
compgen -G "android/app/build.gradle*" >/dev/null && { ON[mobile]=1; WHY[mobile]="android/ project"; }
compgen -G "ios/*.xcodeproj" >/dev/null && { ON[mobile]=1; WHY[mobile]="ios/ project"; }
[ -f ios/Podfile ] && { ON[mobile]=1; WHY[mobile]="ios/Podfile"; }

OPENAPI="$(find . -maxdepth 4 -not -path '*/node_modules/*' -not -path './.git/*' \
  \( -iname 'openapi*.yaml' -o -iname 'openapi*.yml' -o -iname 'openapi*.json' \
     -o -iname 'swagger*.yaml' -o -iname 'swagger*.yml' -o -iname 'swagger*.json' \) 2>/dev/null | sort | head -1)"
OPENAPI="${OPENAPI#./}"
[ -n "$OPENAPI" ] && { ON[api]=1; WHY[api]="$OPENAPI"; }
[ -f go.mod ] && BACKEND="${BACKEND:-go.mod}"
grep -qiE 'fastapi|django|flask' pyproject.toml requirements*.txt 2>/dev/null && BACKEND="${BACKEND:-python web framework}"
[ -f pom.xml ] && BACKEND="${BACKEND:-pom.xml}"

DOCKERFILE="$(find . -maxdepth 3 -not -path '*/node_modules/*' -not -path './.git/*' \
  \( -name Dockerfile -o -name 'Dockerfile.*' -o -name Containerfile \) 2>/dev/null | sort | head -1)"
DOCKERFILE="${DOCKERFILE#./}"
[ -n "$DOCKERFILE" ] && { ON[container]=1; WHY[container]="$DOCKERFILE"; }

for d in brands/*/; do
  [ -d "$d" ] || continue
  b="$(basename "$d")"; [ "$b" = "_template" ] && continue
  BRANDS+=("$b")
done
[ ${#BRANDS[@]} -gt 0 ] && { ON[brands]=1; WHY[brands]="brands: ${BRANDS[*]}"; }

# ---------- overrides ----------
in_list() { local x="$1" l="$2"; [[ ",$l," == *",$x,"* ]]; }
# Owner choices are kept: --with stays on and --without stays off until the other flag flips it.
# Owner paths in .agent-stack.json win over detection while the path exists.
if [ -f .agent-stack.json ]; then
  PREV_FORCED="$(jq -r '(.forced // []) | join(",")' .agent-stack.json 2>/dev/null || true)"
  PREV_DISABLED="$(jq -r '(.disabled // []) | join(",")' .agent-stack.json 2>/dev/null || true)"
  for c in $(echo "$PREV_FORCED" | tr ',' ' '); do
    in_list "$c" "$WITHOUT" || in_list "$c" "$WITH" || WITH="${WITH:+$WITH,}$c"
  done
  for c in $(echo "$PREV_DISABLED" | tr ',' ' '); do
    in_list "$c" "$WITH" || in_list "$c" "$WITHOUT" || WITHOUT="${WITHOUT:+$WITHOUT,}$c"
  done
  op="$(jq -r '.paths.web_dir // ""' .agent-stack.json 2>/dev/null || true)"; [ -n "$op" ] && [ -d "$op" ] && WEB_DIR="$op"
  op="$(jq -r '.paths.openapi // ""' .agent-stack.json 2>/dev/null || true)"; [ -n "$op" ] && [ -f "$op" ] && OPENAPI="$op"
  op="$(jq -r '.paths.dockerfile // ""' .agent-stack.json 2>/dev/null || true)"; [ -n "$op" ] && [ -f "$op" ] && DOCKERFILE="$op"
fi
for c in "${ALL[@]}"; do
  if in_list "$c" "$WITH"; then ON[$c]=1; WHY[$c]="${WHY[$c]:-forced by --with (kept in .agent-stack.json)}"; fi
  if in_list "$c" "$WITHOUT"; then ON[$c]=0; WHY[$c]="off by --without"; fi
done
for c in $(echo "$WITH,$WITHOUT" | tr ',' ' '); do
  [[ " ${ALL[*]} " == *" $c "* ]] || { echo "unknown component: $c" >&2; exit 2; }
done
if [ "${ON[fastlane]}" = 1 ] && [ "${ON[mobile]}" = 0 ]; then warn "fastlane needs mobile; turning it off"; ON[fastlane]=0; WHY[fastlane]="off: needs mobile"; fi
if [ "${ON[mobsf]}" = 1 ] && [ "${ON[mobile]}" = 0 ]; then warn "mobsf needs mobile; turning it off"; ON[mobsf]=0; WHY[mobsf]="off: needs mobile"; fi
[ "${ON[web]}" = 1 ] && [ -z "$WEB_DIR" ] && WEB_DIR="."

# ---------- release type ----------
RELEASE_TYPE=simple
if   [ -f mix.exs ]; then RELEASE_TYPE=elixir   # first: a package.json (assets, e2e tests) or a root Cargo workspace (NIFs) beside it is not the app
elif [ -f package.json ] && [ "$(pkg_files | wc -l)" -eq 1 ]; then RELEASE_TYPE=node
elif [ -f pyproject.toml ]; then RELEASE_TYPE=python
elif [ -f go.mod ]; then RELEASE_TYPE=go
elif [ -f Cargo.toml ]; then RELEASE_TYPE=rust
fi
# re-init: release-please-config.json is never rewritten, so its type wins over a newly detected one
if [ -f release-please-config.json ]; then
  _rt="$(jq -r '.packages["."]["release-type"] // empty' release-please-config.json 2>/dev/null || true)"
  [ -z "$_rt" ] || RELEASE_TYPE="$_rt"
fi
# origin/HEAD, else the first <remote>/HEAD, else the current branch when it is main or master, else main
DEFAULT_BRANCH="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null \
  || git for-each-ref --format='%(symref:short)' 'refs/remotes/*/HEAD' 2>/dev/null | grep -m1 . || true)"
DEFAULT_BRANCH="${DEFAULT_BRANCH#*/}"
if [ -z "$DEFAULT_BRANCH" ]; then
  case "$(git symbolic-ref --short HEAD 2>/dev/null || true)" in main) DEFAULT_BRANCH=main ;; master) DEFAULT_BRANCH=master ;; *) DEFAULT_BRANCH=main ;; esac
fi

# ---------- forge ----------
# github: Actions CI, release-please, Renovate app, .github/CODEOWNERS. forgejo, gitea: CODEOWNERS (path regex) and
# PR template in .forgejo/ or .gitea/. gitlab: .gitlab/CODEOWNERS and MR template. No GitHub-only files elsewhere
# (runner labels and action sources differ per instance). bitbucket, gerrit, other: no forge files.
# Order: --forge, .agent-stack.json, .forgejo/ .gitea/ .gitlab/ folder, remote host (origin, else the first remote).
# Kept in .agent-stack.json. Self-hosted hosts are 'other' here: 'agent-repo-access setup' probes them and records the real type.
REMOTE=origin; git remote get-url origin >/dev/null 2>&1 || REMOTE="$(git remote 2>/dev/null | sed -n 1p)"
REMOTE_HOST="$( [ -z "$REMOTE" ] || git remote get-url "$REMOTE" 2>/dev/null | sed -E 's#^[a-z+]+://##; s#^[^@/]*@##; s#[:/].*##' || true)"
FORGE_PREV="$(jq -r '.forge // empty' .agent-stack.json 2>/dev/null || true)"
if [ -n "$FORGE_ARG" ]; then FORGE="$FORGE_ARG"; FORGE_WHY="--forge"
elif [ -n "$FORGE_PREV" ]; then FORGE="$FORGE_PREV"; FORGE_WHY="kept in .agent-stack.json (change: --forge)"
elif [ -d .forgejo ]; then FORGE=forgejo; FORGE_WHY=".forgejo/ folder"
elif [ -d .gitea ]; then FORGE=gitea; FORGE_WHY=".gitea/ folder"
elif [ -d .gitlab ] || [ -f .gitlab-ci.yml ]; then FORGE=gitlab; FORGE_WHY=".gitlab/ folder or .gitlab-ci.yml"
else
  case "$REMOTE_HOST" in
    "") FORGE=github; FORGE_WHY="no remote (default; change: --forge)" ;;
    github.com) FORGE=github; FORGE_WHY="$REMOTE on github.com" ;;
    codeberg.org) FORGE=forgejo; FORGE_WHY="$REMOTE on codeberg.org" ;;
    gitlab.com) FORGE=gitlab; FORGE_WHY="$REMOTE on gitlab.com" ;;
    bitbucket.org) FORGE=bitbucket; FORGE_WHY="$REMOTE on bitbucket.org" ;;
    *) FORGE=other; FORGE_WHY="$REMOTE on $REMOTE_HOST: no forge files (self-hosted: agent-repo-access setup detects the type, or --forge)" ;;
  esac
fi

# ---------- plan ----------
echo
echo "Repo: $ROOT  (default branch: $DEFAULT_BRANCH, release type: $RELEASE_TYPE)"
echo "Forge: $FORGE ($FORGE_WHY)"
printf '%-10s %-4s %s\n' COMPONENT ON REASON
for c in "${ALL[@]}"; do
  tag=""; [[ " ${OPT_IN[*]} " == *" $c "* ]] && tag=" (opt-in)"
  printf '%-10s %-4s %s\n' "$c" "$([ "${ON[$c]}" = 1 ] && echo yes || echo no)" "${WHY[$c]:-not found}$tag"
done
[ -n "$BACKEND" ] && [ "${ON[api]}" = 0 ] && warn "backend found ($BACKEND) but no OpenAPI file: add one to turn on 'api' (contract tests)."
echo
[ "$DRY" = 1 ] && exit 0
if [ "$YES" != 1 ]; then
  if [ -t 0 ]; then read -r -p "Write these files? [y/N] " a; [[ "$a" =~ ^[Yy] ]] || exit 0
  else echo "No terminal: re-run with --yes after you agree with the plan." >&2; exit 1; fi
fi

# ---------- writers ----------
WROTE=(); SKIPPED=(); OWNER_TODO=(); REMOVED=(); GEN=()
# Files written by earlier runs (.agent-stack.json .files): one the owner deleted is not written again.
declare -A PREV_FILE=()
if [ -f .agent-stack.json ]; then
  while IFS= read -r f; do [ -n "$f" ] && PREV_FILE[$f]=1; done < <(jq -r '(.files // [])[]' .agent-stack.json 2>/dev/null || true)
fi
put() { # put <path>  (content on stdin), never overwrite, never re-create an owner-deleted file
  local p="$1"
  GEN+=("$p")
  if [ -e "$p" ]; then SKIPPED+=("$p"); cat >/dev/null; return 0; fi
  if [ -n "${PREV_FILE[$p]:-}" ]; then REMOVED+=("$p"); cat >/dev/null; return 0; fi
  mkdir -p "$(dirname "$p")"; cat > "$p"; WROTE+=("$p")
}
renew() { # renew <path> <sha256>...: an unchanged copy from an earlier kit goes, so the put after it writes the new one
  local p="$1" s h; shift
  [ -f "$p" ] || return 0
  s="$(sed -e 's|^WEB=".*"$|WEB=|' -e 's|web files in .* (diff|(diff|' -e 's/|| echo origin\/[^)]*)/)/' -e "s|'npm ci' in .*, then|then|" "$p" | sha256sum)"
  for h in "$@"; do [ "${s%% *}" != "$h" ] || { rm -f "$p"; unset "PREV_FILE[$p]"; return 0; }; done
}
wrote() { local w; for w in "${WROTE[@]}"; do [ "$w" = "$1" ] && return 0; done; return 1; }
ignore_line() { # add a .gitignore line once
  touch .gitignore
  grep -qxF -- "$1" .gitignore || { echo "$1" >> .gitignore; WROTE+=(".gitignore: $1"); }
}
