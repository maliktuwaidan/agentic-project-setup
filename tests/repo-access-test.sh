#!/usr/bin/env bash
# Usage: tests/repo-access-test.sh <kit dir> <dir with the fnox binary>
# agent-repo-access, agent-forge and private deps in a temp HOME: real agent-secrets store, stub gh and forge,
# no network (host keys pre-trusted, forge probes off).
set -uo pipefail
[ -n "${2:-}" ] || { echo "usage: $0 <kit dir> <dir with the fnox binary> (CI: distro-install.yml)" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; FNOXBIN="$(cd "$2" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; mkdir -p "$T/bin" "$T/.ssh"
export HOME="$T" PATH="$T/bin:$FNOXBIN:/usr/local/bin:/usr/bin:/bin" AGENT_ACCESS_PROBE=0 GIT_TERMINAL_PROMPT=0
unset FNOX_CONFIG_DIR AGENT_SECRETS_DIR XDG_CONFIG_HOME CLAUDE_CONFIG_DIR AGENT_SSH_SOCK GH_TOKEN GITHUB_TOKEN
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
ln -s "$KIT/secrets.sh" "$T/bin/agent-secrets"; ln -s "$KIT/repo-access.sh" "$T/bin/agent-repo-access"; ln -s "$KIT/forge.sh" "$T/bin/agent-forge"
fails=0; ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
tty() { printf "%b" "${2:-}" | script -qec "$1" /dev/null >/dev/null 2>&1; }   # owner at a terminal
# stubs: log their arguments; 'pr checks' says $T/checkserr on stderr and exits with the code in $T/checks; 'pr view' prints $T/reviews, $T/mergeable or its --jq on $T/head (see pr_head);
# 'pr merge' fails when $T/mergefail exists; 'api graphql' prints $T/threads
for s in gh forge; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/calls"\n[ "$1 $2" = "auth status" ] && exit 0\ncase "$*" in *"pr checks"*) [ -f %s/checkserr ] && cat %s/checkserr >&2; exit "$(cat %s/checks 2>/dev/null || echo 0)" ;; *"pr view"*reviews*) cat %s/reviews 2>/dev/null ;; *"pr view"*headRefName*) [ -f %s/head ] && { for q; do :; done; jq -r "$q" %s/head; } ;; *"pr view"*mergeable*) cat %s/mergeable 2>/dev/null ;; *"pr merge"*) [ -f %s/mergefail ] && { echo "X Pull request is not mergeable: the base branch policy prohibits the merge." >&2; exit 1; } ;; *"api graphql"*) cat %s/threads 2>/dev/null ;; esac\n[ "%s" = forge ] && [ -z "$FORGE_TOKEN" ] && echo "no token" >> "%s/calls"\nexit 0\n' \
    "$s" "$T" "$T" "$T" "$T" "$T" "$T" "$T" "$T" "$T" "$T" "$s" "$T" > "$T/bin/$s"; chmod +x "$T/bin/$s"
done
pr_head() { jq -n --arg b "$1" --argjson x "${2:-false}" '{headRefName: $b, isCrossRepository: $x}' > "$T/head"; }   # pr_head <branch> [true: from a fork]
agent-secrets init >/dev/null 2>&1
echo "git.example.net ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" > "$T/.ssh/known_hosts"

# ---------- URL parsing ----------
out="$(bash -c ". '$KIT/lib/access-detect.sh'
  for u in git@github.com:o/r.git https://gitlab.example.com/g/sub/r.git ssh://git@git.example.net:2222/o/r.git https://u@bitbucket.org/ws/r; do
    parse_url \"\$u\"; echo \"\$U_SCHEME|\$U_HOST|\$U_PORT|\$U_PATH|\$(ssh_url)|\$(https_url)\"; done")"
[ "$out" = "ssh|github.com||o/r|git@github.com:o/r.git|https://github.com/o/r.git
https|gitlab.example.com||g/sub/r|git@gitlab.example.com:g/sub/r.git|https://gitlab.example.com/g/sub/r.git
ssh|git.example.net|2222|o/r|ssh://git@git.example.net:2222/o/r.git|https://git.example.net/o/r.git
https|bitbucket.org||ws/r|git@bitbucket.org:ws/r.git|https://bitbucket.org/ws/r.git" ] && ok "parse_url, ssh_url, https_url" || no "parse_url: $out"

# ---------- HTTPS token (self-hosted GitLab) ----------
R="$T/work/app"; mkdir -p "$R"; cd "$R" || exit 1; git init -q; git remote add origin https://gitlab.example.com/g/app.git
tty "agent-secrets set FORGE_TOKEN" 'glpat-test-token-123\nglpat-test-token-123\n'
agent-repo-access setup --forge gitlab --access https --yes >"$T/out" 2>&1; rc=$?
[ "$rc" = 3 ] && grep -q 'WARN .*fetch' "$T/out" && ok "setup ends with a check (no network: WARN, exit 3)" || no "setup rc=$rc: $(tail -3 "$T/out")"
K=credential.https://gitlab.example.com.helper
[ "$(git config --local --get-all "$K" | head -1)" = "" ] && grep -q 'git-credential FORGE_TOKEN --user oauth2' <<<"$(git config --local --get-all "$K")" \
  && ok "credential helper for the repo's host: reset, then the store (user oauth2)" || no "credential helper"
pw="$(printf 'protocol=https\nhost=gitlab.example.com\n\n' | git credential fill 2>/dev/null | sed -n 's/^password=//p')"
[ "$pw" = glpat-test-token-123 ] && ok "git credential fill gets the token" || no "credential fill: $pw"
fill() { printf 'protocol=https\nhost=%s\n\n' "$1" | git credential fill 2>/dev/null | sed -n 's/^password=//p'; }
helpers() { git config --local --name-only --get-regexp '^credential\.' | sort -u; }
[ -z "$(fill other.example.org)" ] && ok "another host gets no token" || no "another host gets the token"
# an older install (one helper for any host), now with an https remote on its own port
git config --local --add credential.helper ''; git config --local --add credential.helper "!agent-secrets git-credential FORGE_TOKEN --user oauth2 --repo-dir $R"
git remote set-url origin https://gitlab.example.com:8443/g/app.git   # a port is its own id in the store: own token and state
tty "agent-secrets set FORGE_TOKEN" 'glpat-port-token-789\nglpat-port-token-789\n'
agent-repo-access setup --forge gitlab --access https --yes >/dev/null 2>&1
[ "$(helpers)" = credential.https://gitlab.example.com:8443.helper ] && [ -z "$(fill other.example.org)" ] \
  && ok "re-run replaces the old any-host helper" || no "old helper: $(helpers)"
[ "$(fill gitlab.example.com:8443)" = glpat-port-token-789 ] && [ -z "$(fill gitlab.example.com)" ] && ok "https port: that host and port only" || no "port: $(helpers)"
git remote set-url origin https://gitlab.example.com/g/app.git; rm -f "$T"/.config/agent-stack/repos/*8443*.json
agent-repo-access setup --yes >/dev/null 2>&1
[ "$(helpers)" = "$K" ] && ok "re-run after a host change leaves one helper" || no "stale helper: $(helpers)"
S="$T/.config/agent-stack/repos/gitlab.example.com__g__app.json"
[ -f "$S" ] && jq -e '.forge == "gitlab" and .access == "https" and .token == "FORGE_TOKEN" and .remote == "origin" and .user == "oauth2"' "$S" >/dev/null \
  && ok "server state file" || no "state: $(cat "$S" 2>/dev/null)"
jq -e '.forge == "gitlab" and .merge.policy == "auto" and .merge.method == "squash"' .agent-stack.json >/dev/null && ok ".agent-stack.json forge and merge" || no ".agent-stack.json"
grep -q '^type = gitlab' .forge && [ -s .claude/rules/forge.md ] && ok ".forge and .claude/rules/forge.md written" || no ".forge / rule"

# ---------- agent-forge ----------
tty "agent-secrets allow FORGE_TOKEN 'forge *'"
echo 8 > "$T/checks"; out="$(agent-forge pr merge 7 2>&1)"; grep -q 'still pending' <<<"$out" && ok "merge waits for pending checks" || no "pending: $out"
echo 1 > "$T/checks"; out="$(agent-forge pr merge 7 2>&1)"; grep -q 'failed' <<<"$out" && ok "merge refused on failed checks" || no "failed: $out"
echo 8 > "$T/checks"; out="$(AGENT_FORGE_LAND_TIMEOUT=0 AGENT_FORGE_POLL=0 agent-forge pr land 7 2>&1)"; grep -q 'still pending after 0s' <<<"$out" && ok "land stops when checks stay pending" || no "land pending: $out"
echo 1 > "$T/checks"; : > "$T/calls"; out="$(agent-forge pr land 7 2>&1)"; grep -q 'failed' <<<"$out" && ! grep -q 'pr merge' "$T/calls" && ok "land stops at a failed check, no merge" || no "land failed: $out"
echo 0 > "$T/checks"; : > "$T/calls"; agent-forge pr land 7 >/dev/null 2>&1
grep -q '^forge --forge-type gitlab --remote origin pr merge 7 --method squash --delete-branch$' "$T/calls" && ok "land merges on green" || no "land merge: $(cat "$T/calls")"
echo 0 > "$T/checks"; : > "$T/calls"; agent-forge pr merge 7 >/dev/null 2>&1
grep -q '^forge --forge-type gitlab --remote origin pr merge 7 --method squash --delete-branch$' "$T/calls" && ! grep -q 'no token' "$T/calls" \
  && ok "merge on green checks, token passed" || no "merge: $(cat "$T/calls")"
jq '.merge.policy = "ask"' .agent-stack.json > x.tmp && mv x.tmp .agent-stack.json
out="$(agent-forge pr merge 7 2>&1)"; grep -q "policy 'ask'" <<<"$out" && ok "policy ask: owner merges" || no "ask: $out"
out="$(agent-forge pr land 7 2>&1)"; grep -q "policy 'ask'" <<<"$out" && ok "land: policy ask stops before waiting" || no "land ask: $out"
: > "$T/calls"; agent-forge pr create --title t >/dev/null 2>&1; grep -q 'forge --forge-type gitlab --remote origin pr create --title t' "$T/calls" && ok "pr create" || no "create"

# ---------- SSH deploy key (self-hosted, port 22) ----------
R2="$T/work/svc"; mkdir -p "$R2"; cd "$R2" || exit 1; git init -q; git remote add origin https://git.example.net/o/svc.git
agent-repo-access setup --forge forgejo --access ssh --merge none --yes >"$T/out" 2>&1
[ "$(git remote get-url origin)" = git@git.example.net:o/svc.git ] && ok "private: remote moved to SSH" || no "ssh url: $(git remote get-url origin)"
grep -q 'agent-secrets ssh SSH_DEPLOY$' <<<"$(git config --local core.sshCommand)" && ok "core.sshCommand uses the store key" || no "sshCommand"
grep -q 'settings/keys' "$T/out" && grep -q 'ssh-ed25519 ' "$T/out" && ok "deploy key printed with its page" || no "deploy key text"
[ -s "$T/.ssh/agent-stack/git.example.net__o__svc/SSH_DEPLOY.pub" ] && ok "repo-scoped key .pub" || no "pub"
out="$(agent-forge pr merge 1 2>&1)"; grep -q "policy 'none'" <<<"$out" && ok "merge none: push only" || no "none: $out"

# ---------- github.com with the gh login ----------
R3="$T/work/gh"; mkdir -p "$R3"; cd "$R3" || exit 1; git init -q; git remote add origin git@github.com:acme/gh.git
echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >> "$T/.ssh/known_hosts"
agent-repo-access setup --access ssh --yes >"$T/out" 2>&1
jq -e '.forge == "github" and .token == ""' "$T/.config/agent-stack/repos/github.com__acme__gh.json" >/dev/null && ok "github.com: gh login, no token" || no "github state"
[ ! -f .forge ] && ok "no .forge for github.com" || no ".forge on github.com"
: > "$T/calls"; agent-forge pr merge 3 >/dev/null 2>&1; grep -q '^gh pr merge 3 --squash --delete-branch$' "$T/calls" && ok "github merge via gh" || no "gh merge: $(cat "$T/calls")"
echo 0 > "$T/checks"; echo 0 > "$T/reviews"; out="$(agent-forge pr land 3 2>&1)"
grep -q 'no review on PR 3' <<<"$out" && ok "land warns on a PR with no review" || no "no review: $out"
echo 2 > "$T/reviews"; out="$(agent-forge pr land 3 2>&1)"; ! grep -q 'no review' <<<"$out" && ok "land: reviewed PR, no warning" || no "reviewed: $out"
echo 1 > "$T/checks"; : > "$T/calls"; echo CONFLICTING > "$T/mergeable"; out="$(agent-forge pr land 3 2>&1)"; rc=$?
[ "$rc" != 0 ] && grep -q 'PR 3 conflicts with its base: merge the base in, push, land again' <<<"$out" && ! grep -q 'pr merge' "$T/calls" \
  && ok "land: a conflict is named, no merge" || no "conflict rc=$rc: $out"
for m in MERGEABLE UNKNOWN ""; do
  echo "$m" > "$T/mergeable"; out="$(AGENT_FORGE_ASK=0 agent-forge pr land 3 2>&1)"; rc=$?
  [ "$rc" != 0 ] && grep -q 'checks on PR 3 failed, or none were reported' <<<"$out" && ok "land: failed checks, mergeable '$m': generic text" || no "mergeable '$m' rc=$rc: $out"
done
echo UNKNOWN > "$T/mergeable"; (sleep 1; echo CONFLICTING > "$T/mergeable") & out="$(AGENT_FORGE_ASK=2 agent-forge pr land 3 2>&1)"
grep -q 'PR 3 conflicts with its base' <<<"$out" && ok "land: asks again while the forge still works out the conflict" || no "unknown, then conflict: $out"
rm -f "$T/mergeable"; : > "$T/calls"; agent-forge pr land 3 >/dev/null 2>&1
[ "$(grep -c 'pr checks' "$T/calls")" = 1 ] && ok "land: a reported failure stops at once" || no "asked again after a failure: $(cat "$T/calls")"
none() { echo "no checks reported on the 'feat/x' branch" > "$T/checkserr"; echo 1 > "$T/checks"; : > "$T/calls"; }
none; out="$(AGENT_FORGE_FIRST_CHECK=1 AGENT_FORGE_ASK=1 agent-forge pr land 3 2>&1)"; rc=$?
[ "$rc" != 0 ] && grep -q 'no check was reported on PR 3 within 1 s' <<<"$out" && ! grep -q 'pr merge' "$T/calls" \
  && ok "land: no check after the wait, refused" || no "none reported rc=$rc: $out"
none; (sleep 1; rm "$T/checkserr") & out="$(AGENT_FORGE_ASK=1 agent-forge pr land 3 2>&1)"
grep -q 'checks on PR 3 failed' <<<"$out" && ! grep -q 'pr merge' "$T/calls" && ok "land: the first check fails after the wait, no merge" || no "none, then failed: $out"
none; (sleep 1; rm "$T/checkserr"; echo 0 > "$T/checks"; sleep 2; echo 1 > "$T/checks") & out="$(AGENT_FORGE_ASK=1 AGENT_FORGE_POLL=4 agent-forge pr land 3 2>&1)"
grep -q 'checks on PR 3 failed' <<<"$out" && ! grep -q 'pr merge' "$T/calls" && ok "land: a fast first check is green before the CI run is there, no merge" || no "fast green, then failed: $out"
wait; none; (sleep 1; echo 0 > "$T/checks") & out="$(AGENT_FORGE_ASK=1 AGENT_FORGE_POLL=1 agent-forge pr land 3 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q 'pr merge 3' "$T/calls" && ok "land: waits for the first check, then merges" || no "none, then green rc=$rc: $out"
wait; echo 0 > "$T/checks"; rm -f "$T/checkserr"
: > "$T/mergefail"; th() { printf '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[%s]}}}}}\n' "$1" > "$T/threads"; }
th '{"isResolved":false},{"isResolved":true}'; out="$(agent-forge pr land 3 2>&1)"; rc=$?
[ "$rc" != 0 ] && grep -q 'PR 3 has 1 unresolved review thread(s); the base branch requires resolved conversations' <<<"$out" \
  && ok "land: merge refused, unresolved threads named" || no "unresolved rc=$rc: $out"
th '{"isResolved":true}'; out="$(agent-forge pr land 3 2>&1)"; rc=$?
[ "$rc" != 0 ] && grep -q 'prohibits the merge' <<<"$out" && ! grep -q 'unresolved' <<<"$out" \
  && ok "land: merge refused, all resolved: gh's message kept" || no "resolved rc=$rc: $out"
rm -f "$T/mergefail" "$T/threads"
L="$T/.local/state/agent-stack/land"; mkdir -p "$L"; : > "$T/calls"
out="$(flock -n -o "$L/github.com__acme__gh-3.lock" agent-forge pr land 3 2>&1)"; rc=$?   # -o: the lock stays with flock, as in another session
[ "$rc" != 0 ] && grep -q 'land for PR 3 is already running' <<<"$out" && ! grep -q 'pr merge' "$T/calls" \
  && ok "second land of one PR refused, no merge" || no "land lock rc=$rc: $out"
git commit -q --allow-empty -m init && git worktree add -q -b feat/x "$T/work/gh-x" && pr_head feat/x
out="$(cd "$T/work/gh-x" && GIT_SSH_COMMAND=false agent-forge pr land 3 2>&1)"
grep -q "git -C $R3 worktree remove $T/work/gh-x" <<<"$out" && grep -q "git -C $R3 branch -D feat/x" <<<"$out" \
  && grep -q 'feat/x on origin: not checked' <<<"$out" && ok "land in the PR worktree: exact cleanup left" || no "cleanup left: $out"
git worktree remove "$T/work/gh-x" && git branch -q -D feat/x
out="$(GIT_SSH_COMMAND=false agent-forge pr land 3 2>&1)"; grep -q 'cleanup after PR 3: worktree and local branch gone' <<<"$out" \
  && ok "land: cleaned reported" || no "cleaned: $out"
# the forge names the branch: pasted into a shell, each cleanup line must keep the name as one plain word
br='feat/x$(touch${IFS}ran);y'; git init -q --bare "$T/bare.git"; git push -q "$T/bare.git" "HEAD:refs/heads/$br"
git worktree add -q -b "$br" "$T/work/gh x" && pr_head "$br"
land_bare() { GIT_SSH_VARIANT=ssh GIT_SSH_COMMAND="git-upload-pack $T/bare.git #" agent-forge pr land 3 2>&1; }   # origin answers with bare.git
out="$(land_bare)"
got="$(cd "$T" && a=() && while IFS= read -r l; do eval "a=($l)"; printf '%s\n' "${a[@]: -1}"; done < <(grep '^  git -C ' <<<"$out") 2>/dev/null)"
[ "$got" = "$T/work/gh x"$'\n'"$br"$'\n'"$br" ] && [ ! -e "$T/ran" ] && ok "land: cleanup lines quote the branch and the worktree" || no "quoting: $got / $out"
out="$(GIT_SSH_COMMAND=false agent-forge pr land 3 2>&1)"
grep -q 'not checked' <<<"$out" && ! grep -qF "$br" <<<"$out" && ok "land: the 'not checked' line quotes the branch too" || no "not checked line: $out"
git worktree remove "$T/work/gh x" && git branch -q -D "$br"
# a branch name that starts with '-': the printed line, run as it is, deletes it
git push -q "$T/bare.git" HEAD:refs/heads/-x; pr_head -x; out="$(land_bare)"; line="$(grep -- '--delete' <<<"$out")"; url="$(git remote get-url origin)"
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$T/bare.git.insteadOf" GIT_CONFIG_VALUE_0="$url" sh -c "$line" >/dev/null 2>&1
[ -n "$line" ] && ! git -C "$T/bare.git" show-ref --verify -q refs/heads/-x && ok "land: the delete line works for a name that starts with -" || no "dash branch: $out"
# a PR from a fork: its branch name says nothing about this repo's branch of that name
git branch feat/x; git push -q "$T/bare.git" HEAD:refs/heads/feat/x; pr_head feat/x true; : > "$T/calls"; out="$(land_bare)"
grep -q 'pr merge 3' "$T/calls" && grep -q 'headRefName,isCrossRepository' "$T/calls" && ! grep -qE 'cleanup|feat/x' <<<"$out" \
  && ok "land: a PR from a fork gets no cleanup report" || no "fork: $out"
git branch -q -D feat/x; rm -f "$T/head"

# ---------- private dependencies ----------
cd "$R" || exit 1
printf '{"dependencies":{"lib":"git+https://git.example.net/o/lib.git"}}\n' > package.json
printf '[submodule "x"]\n\tpath = x\n\turl = https://git.example.net/o/x.git\n' > .gitmodules
tty "agent-secrets set GIT_TOKEN_GIT_EXAMPLE_NET --global" 'read-token-456\nread-token-456\n'
agent-repo-access deps --dep-host git.example.net --user bot --yes >"$T/out" 2>&1
grep -q 'git.example.net https' "$T/out" && ok "deps: hosts found in package.json and .gitmodules" || no "deps scan: $(cat "$T/out")"
pw="$(cd "$T" && printf 'protocol=https\nhost=git.example.net\n\n' | git credential fill 2>/dev/null | sed -n 's/^password=//p')"
[ "$pw" = read-token-456 ] && ok "deps: global helper gives the read token" || no "deps helper: $pw"
jq -e '.private.deps == ["git.example.net"]' .agent-stack.json >/dev/null && ok "deps recorded in .agent-stack.json" || no "deps record"

# ---------- check --all, remove ----------
out="$(agent-repo-access check --all 2>&1)"; rc=$?
[ "$rc" = 3 ] && [ "$(grep -c '^WARN .*fetch' <<<"$out")" = 3 ] && ok "check --all: every repo, WARN without network" || no "check --all rc=$rc: $out"
cd "$R2" && agent-repo-access remove >/dev/null 2>&1
! git config --local core.sshCommand >/dev/null && [ ! -f "$T/.config/agent-stack/repos/git.example.net__o__svc.json" ] && ok "remove" || no "remove"
# a repo set up in a git worktree (.git is a file there) is not "gone"
f="$(ls "$T/.config/agent-stack/repos/"*.json | head -1)"; d="$(jq -r .repo_dir "$f")"
git -C "$d" worktree add -q "$T/wt" 2>/dev/null; jq --arg w "$T/wt" '.repo_dir = $w' "$f" > "${f%.json}-wt.json"
out="$(agent-repo-access check --all 2>&1)"
[ -f "$T/wt/.git" ] && ! grep -q "$T/wt: repo folder gone" <<<"$out" && ok "check --all: a worktree is not gone" || no "worktree: $out"

# leaving https (switch to ssh, or remove) takes the helper away and keeps the user's own
cd "$R" || exit 1; echo "gitlab.example.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >> "$T/.ssh/known_hosts"
git config --local credential.https://own.example.org.helper store
agent-repo-access setup --access ssh --yes >/dev/null 2>&1
[ "$(helpers)" = credential.https://own.example.org.helper ] && ok "switch to ssh drops the token helper" || no "after ssh: $(helpers)"
agent-repo-access setup --access https --yes >/dev/null 2>&1; agent-repo-access remove >/dev/null 2>&1
[ "$(helpers)" = credential.https://own.example.org.helper ] && ok "remove drops the token helper only" || no "after remove: $(helpers)"

# an older any-host helper: check says so; the user's own helper on a key the tool wrote to stays
own() { git config --local --get-all "${1:-credential.helper}"; }
agent-repo-access setup --forge gitlab --access https --yes >/dev/null 2>&1
git config --local --add credential.helper ''; git config --local --add credential.helper "!agent-secrets git-credential FORGE_TOKEN --user oauth2 --repo-dir $R"
git config --local --add credential.helper store
out="$(agent-repo-access check 2>&1)"; rc=$?
[ "$rc" = 3 ] && grep -q 'WARN .*any host.*agent-repo-access setup' <<<"$out" && ok "check: WARN on an older any-host helper" || no "old helper check rc=$rc: $out"
out="$(agent-repo-access setup --forge gitlab --access https --yes 2>&1)"
[ "$(own)" = store ] && ! grep -q 'any host' <<<"$out" && ok "setup keeps the user's own helper, drops the old one" || no "after setup: $(own)"
git config --local --add "$K" store
agent-repo-access remove >/dev/null 2>&1
[ "$(own)" = store ] && [ "$(own "$K")" = store ] && ok "remove keeps the user's own helpers" || no "after remove: $(own) / $(own "$K")"

pkill -f "ssh-agent -a $T" 2>/dev/null
echo "fails=$fails"; [ "$fails" = 0 ]
