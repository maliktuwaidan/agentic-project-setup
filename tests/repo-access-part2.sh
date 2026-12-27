# shellcheck shell=bash disable=SC2015,SC2154
# Part 2 of repo-access-test.sh (sourced: its T, R, K, tty, ok, no): which hosts get the token helper, and when it goes.
# Two functions, called where their cases belong in the main run.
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
