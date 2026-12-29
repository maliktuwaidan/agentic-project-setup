#!/usr/bin/env bash
# Usage: tests/security-schedule-test.sh <kit dir>
# Decision 39: security scans run in security.yml every 3 days, not on PRs, pushes or commits; security-gate.sh blocks stale or failed scans.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/bin" "$T/repo"
export HOME="$T/home" AGENT_TEMPLATE="$KIT/project-template"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }

git -C "$T/repo" init -q; git -C "$T/repo" remote add origin https://github.com/o/r.git
(cd "$T/repo" && bash "$KIT/project-init.sh" --yes > "$T/out" 2>&1) || no "agent-project-init exit"
R="$T/repo"
for j in secrets sast deps workflows; do
  grep -q "^  $j:" "$R/.github/workflows/security.yml" && ! grep -q "^  $j:" "$R/.github/workflows/ci.yml" \
    && ok "job $j only in security.yml" || no "job $j placement"
done
grep -q "^  size:" "$R/.github/workflows/ci.yml" && ok "size stays in ci.yml" || no "size job"
grep -q 'cron: "17 2 \*/3 \* \*"' "$R/.github/workflows/security.yml" && ! grep -Eq '^  (pull_request|push):' "$R/.github/workflows/security.yml" \
  && ok "security.yml: every 3 days, no PR or push trigger" || no "security.yml triggers"
! grep -q 'gitleaks git' "$R/lefthook.yml" && grep -q check-file-size "$R/lefthook.yml" && ok "lefthook: no gitleaks, file size kept" || no "lefthook"
[ -f "$R/scripts/security-gate.sh" ] && grep -q 'security-gate.sh' "$T/out" && ok "gate script and deploy step" || no "gate script"

# older repo: gitleaks still in lefthook.yml and ci.yml: owner steps, files untouched
printf 'pre-commit:\n  commands:\n    secrets:\n      run: gitleaks git --pre-commit --staged\n' > "$R/lefthook.yml"
printf 'jobs:\n  secrets:\n    run: gitleaks\n' > "$R/.github/workflows/ci.yml"
(cd "$R" && bash "$KIT/project-init.sh" --yes > "$T/out2" 2>&1)
grep -q "lefthook.yml: delete the pre-commit 'secrets'" "$T/out2" && grep -q 'ci.yml: delete the jobs secrets' "$T/out2" \
  && grep -q gitleaks "$R/lefthook.yml" && ok "older repo: owner steps, files kept" || no "older repo steps"

# gate, with a stub gh that prints what --jq would return
cat > "$T/bin/gh" <<'EOF'
#!/bin/sh
[ -n "${GH_FAIL:-}" ] && exit 1
printf '%s\n' "$GH_OUT"
EOF
chmod +x "$T/bin/gh"
gate() { (cd "$R" && PATH="$T/bin:$PATH" GH_OUT="$1" GH_FAIL="${2:-}" sh scripts/security-gate.sh main >/dev/null 2>&1); echo $?; }
TAB=$'\t'
[ "$(gate "success${TAB}5${TAB}u")" = 0 ] && ok "gate: fresh pass" || no "gate: fresh pass"
[ "$(gate "success${TAB}72${TAB}u")" = 0 ] && ok "gate: 72 h passes" || no "gate: 72 h"
[ "$(gate "success${TAB}73${TAB}u")" = 1 ] && ok "gate: 73 h blocks" || no "gate: 73 h"
[ "$(gate "failure${TAB}1${TAB}u")" = 1 ] && ok "gate: failed scan blocks" || no "gate: failed scan"
[ "$(gate "cancelled${TAB}1${TAB}u")" = 1 ] && ok "gate: cancelled scan blocks" || no "gate: cancelled"
[ "$(gate none)" = 1 ] && ok "gate: no run blocks" || no "gate: no run"
[ "$(gate x 1)" = 2 ] && ok "gate: gh error blocks" || no "gate: gh error"
[ "$(gate "success${TAB}abc${TAB}u")" = 2 ] && ok "gate: bad output blocks" || no "gate: bad output"
[ "$(cd "$R" && PATH="$T/bin:$PATH" SECURITY_MAX_AGE_HOURS=200 GH_OUT="success${TAB}100${TAB}u" sh scripts/security-gate.sh main >/dev/null 2>&1; echo $?)" = 0 ] \
  && ok "gate: SECURITY_MAX_AGE_HOURS" || no "gate: max age env"

# check-file-size: framework schema dumps are generated output, not code
S="$T/size"; mkdir -p "$S/db/migrate" "$S/app/db"
for f in structure.sql schema.sql db/schema.rb app/db/structure.sql db/migrate/x.sql; do head -c 20000 /dev/zero | tr '\0' 'a' > "$S/$f"; done
sz() { (cd "$S" && sh "$R/scripts/check-file-size.sh" "$1" >/dev/null 2>&1; echo $?); }
for f in structure.sql schema.sql db/schema.rb app/db/structure.sql; do
  [ "$(sz "$f")" = 0 ] && ok "size: $f not refused" || no "size: $f refused"
done
[ "$(sz db/migrate/x.sql)" != 0 ] && ok "size: migration .sql over cap refused" || no "size: migration .sql"

exit "$fails"
