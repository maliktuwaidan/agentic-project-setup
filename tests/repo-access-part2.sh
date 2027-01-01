# shellcheck shell=bash disable=SC2015,SC2154
# Part 2 of repo-access-test.sh (sourced: its T, R, K, tty, ok, no): which hosts get the token helper, and when it goes.
# And land_conflict_cases. Functions, called where their cases belong in the main run.
fill() { printf 'protocol=https\nhost=%s\n\n' "$1" | git credential fill 2>/dev/null | sed -n 's/^password=//p'; }
helpers() { git config --local --name-only --get-regexp '^credential\.' | sort -u; }
own() { git config --local --get-all "${1:-credential.helper}"; }

helper_host_cases() {   # right after the first https setup, in $R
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
}

land_conflict_cases() {   # in the github.com repo: PR 3 has checks that stay pending
  local out rc
  echo 8 > "$T/checks"; echo MERGEABLE > "$T/mergeable"; : > "$T/calls"; (sleep 1; echo CONFLICTING > "$T/mergeable") &
  out="$(AGENT_FORGE_LAND_TIMEOUT=6 AGENT_FORGE_POLL=2 agent-forge pr land 3 2>&1)"; rc=$?; wait
  [ "$rc" != 0 ] && grep -q 'PR 3 conflicts with its base: merge the base in, push, land again' <<<"$out" && ! grep -q 'pr merge' "$T/calls" \
    && ok "land: a conflict that comes while checks are pending stops the wait" || no "conflict while pending rc=$rc: $out"
  echo UNKNOWN > "$T/mergeable"; : > "$T/calls"
  out="$(AGENT_FORGE_LAND_TIMEOUT=2 AGENT_FORGE_POLL=1 AGENT_FORGE_ASK=60 timeout 30 agent-forge pr land 3 2>&1)"
  grep -q 'still pending after 2s' <<<"$out" && [ "$(grep -c mergeable "$T/calls")" = 3 ] \
    && ok "land: merge state unknown while pending: asked once a round, the wait goes on" || no "unknown while pending: $out"
  rm -f "$T/mergeable"
}

helper_leave_cases() {   # last: it changes and removes the setup of $R
  # leaving https (switch to ssh, or remove) takes the helper away and keeps the user's own
  cd "$R" || exit 1; echo "gitlab.example.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >> "$T/.ssh/known_hosts"
  git config --local credential.https://own.example.org.helper store
  agent-repo-access setup --access ssh --yes >/dev/null 2>&1
  [ "$(helpers)" = credential.https://own.example.org.helper ] && ok "switch to ssh drops the token helper" || no "after ssh: $(helpers)"
  agent-repo-access setup --access https --yes >/dev/null 2>&1; agent-repo-access remove >/dev/null 2>&1
  [ "$(helpers)" = credential.https://own.example.org.helper ] && ok "remove drops the token helper only" || no "after remove: $(helpers)"

  # an older any-host helper: check says so; the user's own helper on a key the tool wrote to stays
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
}

forge_head_cases() { # pr head: one form for gh and forge, and an error when the forge says nothing useful
  local d="$T/headbin" out; mkdir -p "$d"
  cat > "$d/gh" <<'EOS'
#!/bin/sh
echo '{"headRefName":"feat/x","headRefOid":"abc","baseRefName":"main","state":"OPEN","isCrossRepository":false}'
EOS
  cat > "$d/forge" <<'EOS'
#!/bin/sh
case "$*" in
  *"--output json pr view 7") echo '{"state":"closed","merged":true,"head":{"ref":"refs/heads/feat/x","sha":"abc","fork":{"owner":"o"}},"base":{"ref":"main"}}' ;;
  *) echo "bad call: $*" >&2; exit 1 ;;
esac
EOS
  chmod +x "$d/gh" "$d/forge"
  out="$(PATH="$d:$PATH" agent-forge pr head 7 2>&1)"
  if [ "$1" = gh ]; then [ "$out" = '{"branch":"feat/x","sha":"abc","base":"main","state":"open","fork":false}' ] && ok "pr head on github.com" || no "pr head gh: $out"
  else [ "$out" = '{"branch":"feat/x","sha":"abc","base":"main","state":"merged","fork":true}' ] && ok "pr head on another forge" || no "pr head forge: $out"; fi
  printf '#!/bin/sh\nexit 1\n' | tee "$d/gh" > "$d/forge"
  PATH="$d:$PATH" agent-forge pr head 7 >/dev/null 2>&1 && no "pr head with no answer: exit 0" || ok "pr head with no answer fails ($1)"
}

forge_no_checks_cases() { # on another forge a PR with no check at all is not green: the forge CLI itself exits 0 there
  local out rc; [ "$(agent-forge remote)" = origin ] && ok "remote: the one of the setup" || no "remote"
  jq '.merge.policy = "auto"' .agent-stack.json > x.tmp && mv x.tmp .agent-stack.json
  : > "$T/nochecks"; echo 0 > "$T/checks"; : > "$T/calls"
  out="$(agent-forge pr checks 7 2>&1)"; rc=$?; [ "$rc" = 1 ] && grep -q 'no checks reported on PR 7' <<<"$out" && ok "pr checks: none reported is not green" || no "none reported rc=$rc: $out"
  out="$(agent-forge pr merge 7 2>&1)"; rc=$?; [ "$rc" != 0 ] && ! grep -q 'pr merge' "$T/calls" && ok "merge refused with no check" || no "merge with no check rc=$rc: $out"
  out="$(AGENT_FORGE_FIRST_CHECK=1 AGENT_FORGE_ASK=1 agent-forge pr land 7 2>&1)"; rc=$?
  [ "$rc" != 0 ] && grep -q 'no check was reported on PR 7 within 1 s' <<<"$out" && ! grep -q 'pr merge' "$T/calls" && ok "land: no check after the wait, refused on another forge" || no "land with no check rc=$rc: $out"
  (sleep 1; rm "$T/nochecks") & out="$(AGENT_FORGE_ASK=1 AGENT_FORGE_POLL=1 agent-forge pr land 7 2>&1)"; rc=$?; wait
  [ "$rc" = 0 ] && grep -q 'pr merge 7' "$T/calls" && ok "land: waits for the first check on another forge, then merges" || no "late check rc=$rc: $out"
  out="$(agent-forge pr checks 7)" && [ "$out" = "status success ci" ] && ok "pr checks shows the checks" || no "pr checks: $out"
  jq '.merge.policy = "ask"' .agent-stack.json > x.tmp && mv x.tmp .agent-stack.json
}

merge_one_commit_case() {   # in the github.com repo
  : > "$T/calls"; AGENT_FORGE_HEAD=abc123 agent-forge pr merge 3 >/dev/null 2>&1; grep -q '^gh pr merge 3 --squash --delete-branch --match-head-commit abc123$' "$T/calls" && ok "github merge of one commit only" || no "merge head: $(cat "$T/calls")"
}

docs_gate_cases() { # decision 74, in the github.com repo: no merge while the PR's own commit lacks a project doc
  local d="$T/docsrepo" out rc sha; export AGENT_TEMPLATE="$KIT/project-template"
  cp .agent-stack.json "$T/as.keep"; echo 0 > "$T/checks"; echo 1 > "$T/reviews"
  mkdir -p "$T/gatebin"; printf '#!/bin/sh\ncase "$*" in *"pr view"*headRefOid*) cat %s/gatehead ;; *) exec %s/bin/gh "$@" ;; esac\n' "$T" "$T" > "$T/gatebin/gh"; chmod +x "$T/gatebin/gh"
  local PATH="$T/gatebin:$PATH"; git init -q "$d"   # the PR's commit
  mkdir -p "$d/docs"; cp -r "$KIT/project-template/docs/project" "$d/docs/"; git -C "$d" add -A; git -C "$d" commit -qm empty
  pr() { sha="$(git -C "$d" rev-parse HEAD)"; jq -n --arg s "$sha" '{headRefName:"feat/docs",headRefOid:$s,baseRefName:"main",state:"OPEN",isCrossRepository:false}' > "$T/gatehead"; git fetch -q "$d" HEAD; }
  pr; : > "$T/calls"; agent-forge pr merge 3 >/dev/null 2>&1; grep -q 'pr merge 3' "$T/calls" && ok "docs gate: not in a repo that was never prepared" || no "docs gate, unprepared repo"
  jq '.components = {web: false}' "$T/as.keep" > .agent-stack.json
  : > "$T/calls"; out="$(agent-forge pr land 3 2>&1)"; rc=$?
  [ "$rc" != 0 ] && grep -q 'PR 3 is held' <<<"$out" && grep -q '11 of 11 project docs' <<<"$out" && ! grep -q 'pr checks\|pr merge' "$T/calls" && ok "docs gate: land held before the wait" || no "docs gate land rc=$rc: $out"
  out="$(agent-forge pr merge 3 2>&1)"; rc=$?; [ "$rc" != 0 ] && grep -q 'architecture.md' <<<"$out" && ! grep -q 'pr merge' "$T/calls" && ok "docs gate: merge held" || no "docs gate merge rc=$rc: $out"
  sed -i -E 's/\[fill: ?([^]]*)\]/\1/g' "$d"/docs/project/*.md; git -C "$d" commit -qam filled; pr
  : > "$T/calls"; out="$(agent-forge pr merge 3 2>&1)"; rc=$?; [ "$rc" = 0 ] && grep -q 'pr merge 3' "$T/calls" && ok "docs gate: filled in, merged" || no "docs gate filled rc=$rc: $out"
  jq '.headRefOid = "1111111111111111111111111111111111111111"' "$T/gatehead" > "$T/h2" && mv "$T/h2" "$T/gatehead"
  : > "$T/calls"; out="$(GIT_SSH_COMMAND=false agent-forge pr merge 3 2>&1)"; rc=$?; [ "$rc" != 0 ] && grep -q 'cannot fetch commit' <<<"$out" && ! grep -q 'pr merge' "$T/calls" && ok "docs gate: a commit it cannot read is not merged" || no "docs gate unknown commit rc=$rc: $out"
  out="$(AGENT_TEMPLATE="$T/none" agent-forge pr merge 3 2>&1)"; grep -q 'check is not installed' <<<"$out" && ok "docs gate: no check installed, no merge" || no "docs gate no check: $out"
  mv "$T/as.keep" .agent-stack.json; rm -f "$T/reviews" "$T/checks"; unset AGENT_TEMPLATE
}
