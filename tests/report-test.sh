#!/usr/bin/env bash
# Usage: tests/report-test.sh <kit dir>
# Failure reports: save, redaction, repeat count, off switch, send (stub gh), bootstrap and install.sh traps (temp HOME)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; export T; trap 'rm -rf "$T"' EXIT   # exported for the stub
mkdir -p "$T/stub" "$T/home"
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state"
unset AGENT_STACK_REPORT AGENT_STACK_RUN GH_TOKEN
R="$XDG_STATE_HOME/agent-stack/reports"; fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
n_reports() { compgen -G "$R/*.report" | grep -c . || true; }
one() { compgen -G "$R/*.report" | head -n 1; }
fld() { sed -n "s/^$1=//p" "$(one)"; }

# stub gh: logs each call; auth state, open issue number and api failure set by files
cat > "$T/stub/gh" <<'EOF'
#!/bin/sh
echo "$*" >> "$T/gh.log"
case "$1 $2" in
  "auth status") [ -f "$T/gh-auth" ] ;;
  "api -X") [ ! -f "$T/gh-down" ] || exit 1; cat "$T/gh-issue" 2>/dev/null; exit 0 ;;
  "issue create") echo "https://github.com/o/r/issues/9" ;;
  "issue comment") exit 0 ;;
  "--version "*) echo "gh version 2.106.0 (2026-12-01)" ;;
esac
EOF
chmod 755 "$T/stub/gh"
export PATH="$T/stub:$PATH"
save() { ( AGENT_STACK_LIB=1 . "$KIT/install.sh"; report_save "$@" ) >/dev/null 2>&1; }
send() { bash "$KIT/report.sh" send >/dev/null 2>&1; }

# save + redaction (no host name, home path, user path, tokens, credentials in URLs)
h="$(uname -n)"
save install_rtk 1 "x $HOME/a /home/bob/b ghp_abcdefghijklmnopqrstuvwxyz0123 TOKEN=s3cr3t https://u:p@ex.com $h" "f.sh:1 g" "$KIT"
m="$(fld msg)"
[ "$(n_reports)" = 1 ] && [ "$(fld step)" = install_rtk ] && [ "$(fld rc)" = 1 ] && ok "summary saved" || no "summary saved"
case "$m" in *"$HOME"*|*bob*|*ghp_*|*s3cr3t*|*u:p@*) no "redaction: $m" ;; *) ok "redaction" ;; esac
if [ "${#h}" -ge 4 ]; then case "$m" in *"$h"*) no "host name redacted: $m" ;; *) ok "host name redacted" ;; esac; fi
grep -q "^kit=$(git -C "$KIT" rev-parse --short HEAD) " "$(one)" && ok "kit commit" || no "kit commit"
save install_rtk 1 "again" "f.sh:1 g" "$KIT"
[ "$(n_reports)" = 1 ] && [ "$(fld seen)" = 2 ] && ok "same fingerprint: one file, seen 2" || no "repeat count"
save install_tools 1 "other" "f.sh:2 g" "$KIT"
[ "$(n_reports)" = 2 ] && ok "other step: second file" || no "other step"
rm -f "$R"/*.report
# a kit checked out as a git worktree (.git is a file there) still reports its commit
git init -q "$T/repo" && git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init \
  && git -C "$T/repo" worktree add -q "$T/wt" 2>/dev/null
save install_rtk 1 "wt" "f.sh:1 g" "$T/wt"
grep -q "^kit=$(git -C "$T/wt" rev-parse --short HEAD) " "$(one)" && ok "kit commit from a worktree" || no "worktree kit commit: $(fld kit)"
rm -f "$R"/*.report

# off switch: env for one run, remembered choice, env wins over choice
AGENT_STACK_REPORT=0 save s 1 m w "$KIT"; [ "$(n_reports)" = 0 ] && ok "AGENT_STACK_REPORT=0: nothing saved" || no "env off"
bash "$KIT/report.sh" off >/dev/null; save s 1 m w "$KIT"
[ "$(n_reports)" = 0 ] && ok "off: nothing saved" || no "off"
AGENT_STACK_REPORT=1 save s 1 m w "$KIT"; [ "$(n_reports)" = 1 ] && ok "AGENT_STACK_REPORT=1 beats off" || no "env on"
: > "$T/gh.log"; touch "$T/gh-auth"; send
[ ! -s "$T/gh.log" ] && [ "$(n_reports)" = 1 ] && ok "off: send does nothing" || no "off send"
bash "$KIT/report.sh" on >/dev/null

# send: gh not logged in, GitHub down, new issue, repeat comments on the open issue
rm -f "$T/gh-auth"; : > "$T/gh.log"; send
[ "$(n_reports)" = 1 ] && ! grep -q '^issue' "$T/gh.log" && ok "no gh login: report waits" || no "no gh login"
touch "$T/gh-auth" "$T/gh-down"; send
[ "$(n_reports)" = 1 ] && ! grep -q '^issue' "$T/gh.log" && ok "GitHub down: report kept, no issue" || no "GitHub down"
rm -f "$T/gh-down"; : > "$T/gh.log"; send
[ "$(n_reports)" = 0 ] && grep -q '^issue create -R maliktuwaidan/agentic-project-setup --title install failure: s on ' "$T/gh.log" \
  && grep -q 'fingerprint: `' "$T/gh.log" && ok "new issue created, report removed" || no "issue create"
save s 1 m w "$KIT"; echo 42 > "$T/gh-issue"; : > "$T/gh.log"; send
[ "$(n_reports)" = 0 ] && grep -q '^issue comment 42 ' "$T/gh.log" && ! grep -q '^issue create' "$T/gh.log" \
  && ok "repeat: comment on open issue #42" || no "repeat comment"
rm -f "$T/gh-issue"

# sudo without a terminal: the owner's command instead of a public issue; any other sudo failure is still reported
printf '#!/bin/sh\n[ -f "$T/sudo-ok" ]\n' > "$T/stub/sudo"; chmod 755 "$T/stub/sudo"
no_tty() { if command -v setsid >/dev/null; then setsid "$@"; else "$@"; fi; }
for m in "sudo: a terminal is required to read the password" "command failed: sudo"; do
  save install_browsers 1 "$m" "install.sh:38 as_root" "$KIT"; : > "$T/gh.log"
  out="$(no_tty bash "$KIT/report.sh" send 2>&1)"
  [ "$(n_reports)" = 1 ] && ! grep -q '^issue' "$T/gh.log" && grep -q 'sudo may need a password.*install.sh --install-prereqs' <<<"$out" \
    && ok "no issue, report kept, owner command printed: $m" || no "sudo without a terminal ($m): $out"
  rm -f "$R"/*.report
done
touch "$T/sudo-ok"; save install_browsers 1 "command failed: sudo" "install.sh:38 as_root" "$KIT"; : > "$T/gh.log"; no_tty bash "$KIT/report.sh" send >/dev/null 2>&1
grep -q '^issue create' "$T/gh.log" && ok "sudo works, its command failed: reported" || no "real sudo command failure not reported"
rm -f "$T/stub/sudo" "$T/gh-auth" "$R"/*.report

# bootstrap: die and a failed command become a summary with the main step; exit code kept
boot() { # boot <step to fail> <body>: run bootstrap main with every step stubbed
  ( # shellcheck disable=SC1091
    source "$KIT/bootstrap.sh" >/dev/null 2>&1
    for s in install_prereqs check_prereqs install_rtk install_graphify_cli install_security_tools install_plugins \
             install_skills install_agents install_config install_permission_mode install_image_fit setup_access setup_auto_update setup_token_report prune_backups setup_github verify; do eval "$s() { :; }"; done
    eval "$1() { helper; }; helper() { $2; }"
    main
  ) >/dev/null 2>&1
}
boot install_plugins 'die "plugin x failed"'; rc=$?
[ "$rc" = 1 ] && [ "$(fld step)" = install_plugins ] && [ "$(fld msg)" = "plugin x failed" ] \
  && case "$(fld where)" in *" helper") true ;; *) false ;; esac && ok "bootstrap die: step, message, where, exit 1" || no "bootstrap die (rc $rc)"
rm -f "$R"/*.report
boot install_config 'false'; rc=$?
[ "$rc" = 1 ] && [ "$(fld step)" = install_config ] && [ "$(fld msg)" = "command failed: false" ] \
  && ok "bootstrap failed command: step, command name" || no "bootstrap failed command (rc $rc, $(fld msg))"
rm -f "$R"/*.report
boot install_config 'SECRET=abc false'; [ "$(fld msg)" = "command failed: (variable assignment)" ] \
  && ok "bootstrap: no assignment values" || no "assignment value leaked: $(fld msg)"
rm -f "$R"/*.report
boot install_config ':'; rc=$?
[ "$rc" = 0 ] && [ "$(n_reports)" = 0 ] && ok "bootstrap success: no report" || no "bootstrap success (rc $rc)"

# install.sh: a failure before bootstrap is saved with its step; exit code kept
mkdir -p "$T/notgit"; touch "$T/notgit/x"
AGENT_STACK_DIR="$T/notgit" sh "$KIT/install.sh" >/dev/null 2>&1; rc=$?
[ "$rc" = 1 ] && [ "$(fld step)" = kit ] && grep -q '^msg=.*exists but is not a git clone' "$(one)" \
  && ok "install.sh failure saved (step kit, exit 1)" || no "install.sh failure (rc $rc)"
rm -f "$R"/*.report
AGENT_STACK_DIR="$T/notgit" sh "$KIT/install.sh" --no-report >/dev/null 2>&1
[ "$(n_reports)" = 0 ] && [ "$(cat "$XDG_CONFIG_HOME/agent-stack/report")" = off ] && ok "install.sh --no-report: nothing saved, kept" || no "install.sh --no-report"

exit "$fails"
