#!/usr/bin/env bash
# agent-stack bootstrap part: checks (--verify). Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

# ---------- verify ----------
verify_kit() { # C: kit clone current, push access, mirror workflow
  local slug behind conc
  if ! git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1; then warn "kit is not a git clone: update with install.sh is off"; return 0; fi
  ok "kit is a git clone"
  if git -C "$HERE" fetch -q origin 2>/dev/null; then
    behind="$(git -C "$HERE" rev-list --count "HEAD..@{u}" 2>/dev/null || echo 0)"
    if [ "$behind" = "0" ]; then ok "kit up to date with origin"; else warn "kit is $behind commit(s) behind: run $HERE/install.sh"; fi
  else warn "cannot reach kit origin (offline?)"; fi
  local st="${XDG_STATE_HOME:-$HOME/.local/state}/agent-stack/last-update" au age
  au="$("$BIN_DIR/agent-stack-update" --status 2>/dev/null | sed -n '1s/^auto-update: //p')"
  case "$au" in
    systemd|cron)
      age=$(( $(date +%s) - $(stat -c %Y "$st" 2>/dev/null || date +%s) ))
      if [ ! -f "$st" ]; then ok "auto-update on ($au), no run yet"
      elif grep -q ' fail ' "$st"; then warn "auto-update: last run failed: $(cut -d' ' -f3- "$st")"
      elif [ "$age" -gt 691200 ]; then warn "auto-update: no successful run in 8 days (a session always running?): agent-stack-update --run --force"
      else ok "auto-update on ($au): $(cut -d' ' -f3- "$st")"; fi ;;
    *) ok "auto-update off (opt-in: install.sh --auto-update)" ;;
  esac
  if [ "$PUSH_KEY" = "1" ]; then
    if "$BIN_DIR/agent-lessons" check-push --repo "$HERE" >/dev/null 2>&1; then ok "kit push over SSH (dry run)"
    else warn "kit push not ready: agent-lessons check-push"; fi
  fi
  slug="$(git -C "$HERE" remote get-url origin | sed -E 's#^(https://github\.com/|git@github\.com:)##; s#\.git$##')"
  if have gh && gh auth status >/dev/null 2>&1; then
    conc="$(gh run list -R "$slug" --workflow mirror-sync.yml -L 1 --json conclusion --jq '.[0].conclusion' 2>/dev/null || true)"
    case "$conc" in
      success) ok "mirror-sync workflow: last run success" ;;
      "") warn "mirror-sync workflow: no run found" ;;
      *) warn "mirror-sync workflow: last run $conc (check FORGEJO_TOKEN)" ;;
    esac
  fi
}

verify() {
  local fail=0 plugins
  ok()  { printf '  \033[32mPASS\033[0m %s\n' "$*"; }
  bad() { printf '  \033[31mFAIL\033[0m %s\n' "$*"; fail=1; }
  chk() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }

  log "verify"
  plugins="$(claude plugin list 2>/dev/null || true)"
  chk "claude runs" claude --version
  local want=(superpowers@superpowers-dev ponytail@ponytail graphify@graphify i-have-adhd@i-have-adhd diagram-design@diagram-design)
  [ "$WITH_TOB" = "1" ] && want+=(differential-review@trailofbits insecure-defaults@trailofbits supply-chain-risk-auditor@trailofbits)
  for p in "${want[@]}"; do
    if grep -q "$p" <<<"$plugins"; then ok "plugin $p"; else bad "plugin $p"; fi
  done
  local m pins=("superpowers-dev=$SUPERPOWERS_REF" "ponytail=$PONYTAIL_REF" "graphify=$GRAPHIFY_REF" "i-have-adhd=$ADHD_REF" "diagram-design=$DIAGRAM_REF")
  [ "$WITH_TOB" = "1" ] && pins+=("trailofbits=$TOB_REF")
  for m in "${pins[@]}"; do
    case "$(market_ref "${m%%=*}")" in
      "${m#*=}") ok "marketplace ${m%%=*} pinned (${m#*=})" ;;
      "?") warn "marketplace ${m%%=*}: pin unknown (no known_marketplaces.json entry)" ;;
      *) bad "marketplace ${m%%=*} not at pin ${m#*=}: rerun $HERE/install.sh" ;;
    esac
  done
  for p in "ecc@" "mattpocock-skills@" "superpowers@claude-plugins-official" "static-analysis@trailofbits" "gh-cli@trailofbits"; do
    if grep -q "$p" <<<"$plugins"; then bad "must NOT be installed: $p"; else ok "absent: $p"; fi
  done
  chk "rtk works (rtk gain)"   rtk gain
  chk "graphify CLI"           graphify --help
  chk "gitleaks $GITLEAKS_V"   tool_is gitleaks "$GITLEAKS_V"
  chk "osv-scanner $OSV_V"     tool_is osv-scanner "$OSV_V" --version
  chk "opengrep $OPENGREP_V"   tool_is opengrep "$OPENGREP_V" --version
  chk "lefthook $LEFTHOOK_V"   tool_is lefthook "$LEFTHOOK_V"
  chk "zizmor $ZIZMOR_PY"      tool_is zizmor "$ZIZMOR_PY" --version
  chk "agent-project-init"     test -x "$BIN_DIR/agent-project-init"
  chk "agent-lessons"          test -x "$BIN_DIR/agent-lessons"
  chk "stack lessons inbox"    test -f "$CLAUDE_DIR/agent-stack/lessons-inbox.md"
  local sk=(grilling domain-modeling grill-with-docs deployment-patterns canary-watch lesson)
  [ "$WITH_RETRO" = "1" ] && sk+=(retro writing-for-agents)
  [ "$WITH_ICM" = "1" ] && sk+=(icm-architect)
  for s in "${sk[@]}"; do chk "skill $s" test -f "$CLAUDE_DIR/skills/$s/SKILL.md"; done
  chk "global CLAUDE.md v3 core" grep -q "agent-stack core v3" "$CLAUDE_DIR/CLAUDE.md"
  chk "MAIN.md installed"      test -s "$CLAUDE_DIR/agent-stack/MAIN.md"
  chk "MAIN.md hook once"      jq -e '[.hooks.SessionStart[]?.hooks[]?.command | select(contains("agent-stack/MAIN.md"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "token env"              jq -e '.env.PONYTAIL_MAP == "0" and .env.GRAPHIFY_HOOK_NUDGE_CAP == "1"' "$CLAUDE_DIR/settings.json"
  chk "CLAUDE.md imports RTK.md" grep -q "^@RTK.md" "$CLAUDE_DIR/CLAUDE.md"
  chk "settings env"           jq -e '.env.PONYTAIL_QUIET_STARTUP == "1"' "$CLAUDE_DIR/settings.json"
  chk "deny guards"            jq -e --argjson d "$PERM_DENY" '[$d[] as $x | (.permissions.deny | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "ask guards"             jq -e --argjson a "$PERM_ASK"  '[$a[] as $x | (.permissions.ask  | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "carve-out after rule"   jq -e '(.permissions.deny | index(["Read(!**/.env.example)"])) > (.permissions.deny | index(["Read(**/.env.*)"]))' "$CLAUDE_DIR/settings.json"
  chk "allow rules (git, gh, agent-secrets)" jq -e --argjson a "$PERM_ALLOW" '[$a[] as $x | (.permissions.allow | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "agent-guard hook once"  jq -e '[.hooks.PreToolUse[]?.hooks[]?.command | select(contains("agent-guard"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "sandbox on, auto-allow, strict, required" jq -e '.sandbox.enabled == true and .sandbox.autoAllowBashIfSandboxed == true and .sandbox.allowUnsandboxedCommands == false and .sandbox.failIfUnavailable == true' "$CLAUDE_DIR/settings.json"
  chk "sandbox excluded commands" jq -e --argjson sb "$SANDBOX_ADD" '[$sb.excludedCommands[] as $x | (.sandbox.excludedCommands | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "sandbox credential env denies" jq -e --argjson sb "$SANDBOX_ADD" '[$sb.credentials.envVars[].name as $n | any(.sandbox.credentials.envVars[]; .name == $n)] | all' "$CLAUDE_DIR/settings.json"
  local pm; pm="$(jq -r '.permissions.defaultMode // "none"' "$CLAUDE_DIR/settings.json" 2>/dev/null)"
  if [ "$pm" = auto ]; then ok "permission mode auto (ask and deny rules, sandbox still apply)"
  else warn "permission mode '$pm' (yours): the kit default is auto; set permissions.defaultMode to auto to stop routine prompts"; fi
  local cv sbad=bad; cv="$(claude --version 2>/dev/null | awk '{print $1}')"
  in_container && sbad=warn   # no user namespaces in containers (distro CI): report, do not fail
  if bwrap_works; then ok "bubblewrap sandbox works"; else "$sbad" "bubblewrap sandbox works (01-prereqs.md)"; fi
  if have socat; then ok "socat"; else "$sbad" "socat missing"; fi
  if version_ge "${cv:-0}" "$CLAUDE_MIN"; then ok "claude $cv (>= $CLAUDE_MIN)"; else "$sbad" "claude ${cv:-none} (want >= $CLAUDE_MIN): claude update"; fi
  chk "fnox $FNOX_V"           tool_is fnox "$FNOX_V" --version
  chk "agent-guard"            test -x "$BIN_DIR/agent-guard"
  chk "agent-secrets"          test -x "$BIN_DIR/agent-secrets"
  if "$BIN_DIR/agent-secrets" doctor >/dev/null 2>&1; then ok "agent-secrets doctor"; else bad "agent-secrets doctor (run it for details)"; fi
  local n; n="$(grep -o 'rtk hook claude' "$CLAUDE_DIR/settings.json" | wc -l)"
  if [ "$n" -eq 1 ]; then ok "rtk hook appears once"; else bad "rtk hook appears $n times (want 1)"; fi
  if [ -e "$CLAUDE_DIR/.i-have-adhd-always" ]; then ok "adhd mode: full (flag set)"; else ok "adhd mode: compact"; fi
  log "token audit"
  if "$BIN_DIR/agent-token-audit" --global; then ok "token budgets"; else bad "token budgets (see agent-token-audit output)"; fi
  chk "project template"       test -f "$CLAUDE_DIR/templates/product-brand-project/CLAUDE.md"
  if have gh && gh auth status >/dev/null 2>&1; then ok "gh logged in"; else warn "gh not logged in (PRs from the agent will fail)"; fi
  if [ -n "${ANTHROPIC_API_KEY:-}" ] || [ -s "$CLAUDE_DIR/.credentials.json" ]; then ok "claude login found"
  else warn "claude not logged in yet: run 'claude' once"; fi
  chk "agent-stack-report"     test -x "$BIN_DIR/agent-stack-report"
  if report_on; then ok "failure reports on (GitHub issue on the kit repo; --no-report turns them off)"
  else ok "failure reports off (--report turns them on)"; fi
  local w; w="$(compgen -G "$REPORT_DIR/*.report" | grep -c . || true)"
  [ "$w" = 0 ] || warn "$w failure report(s) waiting: sent at the end of this run when gh is logged in (agent-stack-report status)"
  log "kit repo"
  verify_kit
  [ "$fail" -eq 0 ] && log "all checks passed" || die "some checks failed (see 04-verify.md)"
}
