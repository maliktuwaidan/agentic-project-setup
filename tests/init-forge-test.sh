#!/usr/bin/env bash
# Usage: tests/init-forge-test.sh <kit dir>
# agent-project-init forge detection: GitHub-only files only on GitHub; Forgejo, Gitea, GitLab files on those (temp repos, temp HOME)
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T=/tmp/init-forge-test
rm -rf /tmp/init-forge-test; mkdir -p "$T/home"
export HOME="$T/home" AGENT_TEMPLATE="$KIT/project-template"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
GH_ONLY=(.github/workflows/ci.yml .github/workflows/release.yml release-please-config.json .release-please-manifest.json renovate.json .github/CODEOWNERS)

new_repo() { # new_repo <origin url or empty> [mkdir .forgejo]
  rm -rf /tmp/init-forge-test/repo; mkdir -p "$T/repo"; git -C "$T/repo" init -q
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

exit "$fails"
