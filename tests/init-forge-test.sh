#!/usr/bin/env bash
# Usage: tests/init-forge-test.sh <kit dir>
# agent-project-init forge detection: GitHub-only files only on GitHub; Forgejo, Gitea, GitLab files on those (temp repos, temp HOME)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
export HOME="$T/home" AGENT_TEMPLATE="$KIT/project-template"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
GH_ONLY=(.github/workflows/ci.yml .github/workflows/security.yml scripts/security-gate.sh .github/workflows/docs.yml .github/workflows/release.yml release-please-config.json .release-please-manifest.json renovate.json .github/CODEOWNERS)

new_repo() { # new_repo <origin url or empty> [mkdir .forgejo]
  rm -rf "${T:?}/repo"; mkdir -p "$T/repo"; git -C "$T/repo" init -q
  [ -z "$1" ] || git -C "$T/repo" remote add origin "$1"
  [ -z "${2:-}" ] || mkdir -p "$T/repo/.forgejo"
}
init() { (cd "$T/repo" && bash "$KIT/project-init.sh" --yes "$@" > "$T/out" 2>&1); }
has_all() { local f; for f in "$@"; do [ -e "$T/repo/$f" ] || return 1; done; }
has_none() { local f; for f in "$@"; do [ ! -e "$T/repo/$f" ] || return 1; done; }
forge() { jq -r .forge "$T/repo/.agent-stack.json"; }

new_repo https://github.com/o/r.git; init
has_all "${GH_ONLY[@]}" .github/PULL_REQUEST_TEMPLATE.md && has_none .forgejo/CODEOWNERS && [ "$(forge)" = github ] \
  && grep -q 'Renovate GitHub App' "$T/out" && ok "github.com: GitHub files, forge github" || no "github.com"

new_repo git@git.example.net:o/r.git yes; init
has_none "${GH_ONLY[@]}" .github/PULL_REQUEST_TEMPLATE.md && has_all .forgejo/CODEOWNERS .forgejo/pull_request_template.md \
  && [ "$(forge)" = forgejo ] && grep -q 'in .forgejo/workflows/' "$T/out" && ! grep -q Renovate "$T/out" \
  && ok ".forgejo/ folder: Forgejo files only, CI step, no Renovate" || no ".forgejo/ folder"
grep -q '^# \.\* ' "$T/repo/.forgejo/CODEOWNERS" && ok "Forgejo CODEOWNERS uses path regex" || no "Forgejo CODEOWNERS syntax"

new_repo https://codeberg.org/o/r.git; init
[ "$(forge)" = forgejo ] && has_none "${GH_ONLY[@]}" && ok "codeberg.org: forgejo" || no "codeberg.org"

new_repo ssh://git@git.example.net:2222/o/r.git; init
[ "$(forge)" = other ] && has_none "${GH_ONLY[@]}" .forgejo/CODEOWNERS && grep -q 'Forge: other (origin on git.example.net' "$T/out" \
  && ok "other host: no forge files, host named in the plan" || no "other host"

new_repo git@git.example.net:o/r.git; init --forge github
has_all "${GH_ONLY[@]}" && [ "$(forge)" = github ] && ok "--forge github on another host" || no "--forge github"
init
[ "$(forge)" = github ] && grep -q 'kept in .agent-stack.json' "$T/out" && ok "rerun keeps the forge" || no "forge kept"
init --forge forgejo
[ "$(forge)" = forgejo ] && has_all "${GH_ONLY[@]}" .forgejo/CODEOWNERS && grep -q 'GitHub-only files from an earlier run' "$T/out" \
  && grep -q 'renovate.json' "$T/out" && ok "switch to forgejo: earlier GitHub files kept and listed" || no "switch to forgejo"

new_repo ""; init
[ "$(forge)" = github ] && ok "no origin: github (default)" || no "no origin"
init --forge sourcehut; [ $? = 2 ] && ok "--forge with a bad value: exit 2" || no "bad --forge"

# GitLab (decision 33): gitlab.com origin, .gitlab/ files, no GitHub-only files, setup hint
new_repo https://gitlab.com/g/sub/r.git; init
[ "$(forge)" = gitlab ] && has_none "${GH_ONLY[@]}" .github/PULL_REQUEST_TEMPLATE.md && has_all .gitlab/CODEOWNERS .gitlab/merge_request_templates/Default.md \
  && grep -q 'in .gitlab-ci.yml' "$T/out" && grep -q 'agent-repo-access setup' "$T/out" && ok "gitlab.com: GitLab files, CI step, setup hint" || no "gitlab.com"
new_repo https://git.example.net/o/r.git; mkdir -p "$T/repo/.gitea"; init
[ "$(forge)" = gitea ] && has_all .gitea/CODEOWNERS .gitea/pull_request_template.md && has_none "${GH_ONLY[@]}" && ok ".gitea/ folder: Gitea files" || no ".gitea/"
new_repo https://bitbucket.org/ws/r.git; init
[ "$(forge)" = bitbucket ] && has_none "${GH_ONLY[@]}" .gitlab/CODEOWNERS && grep -q 'bitbucket-pipelines.yml' "$T/out" && ok "bitbucket.org: no forge files, CI step" || no "bitbucket.org"

# Detection without an 'origin' remote, and Elixir (plan only: --dry-run)
plan() { (cd "$T/repo" && bash "$KIT/project-init.sh" --dry-run > "$T/out" 2>&1); }
new_repo ""; git -C "$T/repo" remote add gitlab https://gitlab.com/g/r.git
git -C "$T/repo" symbolic-ref refs/remotes/gitlab/HEAD refs/remotes/gitlab/master; plan
grep -q 'default branch: master,' "$T/out" && ok "non-origin remote HEAD: default branch master" || no "non-origin remote HEAD"
grep -q '^Forge: gitlab (gitlab on gitlab.com)' "$T/out" && ok "non-origin remote on gitlab.com: forge gitlab" || no "non-origin gitlab.com"
new_repo ""; git -C "$T/repo" symbolic-ref HEAD refs/heads/master; plan
grep -q 'default branch: master,' "$T/out" && ok "no remote HEAD, on master: default branch master" || no "current branch master"
new_repo ""; git -C "$T/repo" symbolic-ref HEAD refs/heads/topic; plan
grep -q 'default branch: main,' "$T/out" && ok "no remote HEAD, on a topic branch: default branch main" || no "topic branch"
new_repo ""; git -C "$T/repo" remote add upstream git@git.example.net:o/r.git; plan
grep -q '^Forge: other (upstream on git.example.net' "$T/out" && ok "non-origin remote on a self-hosted host: forge other" || no "non-origin self-hosted"
init; [ "$(forge)" = other ] && has_none "${GH_ONLY[@]}" && ok "non-origin self-hosted: no GitHub files" || no "non-origin self-hosted files"
new_repo ""; printf 'defp deps, do: [\n  {:phoenix, "~> 1.7"}\n]\n' > "$T/repo/mix.exs"; plan
grep -q 'release type: elixir)' "$T/out" && grep -qE '^web +yes +.*mix.exs' "$T/out" && ok "Phoenix mix.exs: release type elixir, web on" || no "Phoenix mix.exs"
new_repo ""; printf 'defp deps, do: [\n  {:jason, "~> 1.4"}\n]\n' > "$T/repo/mix.exs"; plan
grep -q 'release type: elixir)' "$T/out" && grep -qE '^web +no ' "$T/out" && ok "plain mix.exs: release type elixir, web off" || no "plain mix.exs"
new_repo ""; printf 'defp deps, do: []\n' > "$T/repo/mix.exs"; printf '[workspace]\nmembers = ["native/x_nif"]\n' > "$T/repo/Cargo.toml"; plan
grep -q 'release type: elixir)' "$T/out" && ok "mix.exs + NIF Cargo workspace: release type elixir" || no "mix.exs + Cargo.toml"
new_repo ""; printf 'defp deps, do: [\n  {:phoenix, "~> 1.7"}\n]\n' > "$T/repo/mix.exs"; echo '{"devDependencies":{"@playwright/test":"1.66.0"}}' > "$T/repo/package.json"; plan
grep -q 'release type: elixir)' "$T/out" && ok "mix.exs + package.json for tests: release type elixir" || no "mix.exs + package.json"

exit "$fails"
