#!/usr/bin/env bash
# agent-stack bootstrap part: checks (--verify). Sourced by bootstrap.sh; not run on its own.
# shellcheck shell=bash disable=SC2034,SC2154  # shared variables live in bootstrap.sh and the other parts

# ---------- verify ----------
unpushed_lessons() { # unpushed_lessons <kit clone>: lessons/* branches not on origin (a fresh clone would lose them)
  local b
  git -C "$1" for-each-ref --format='%(refname:short)' 'refs/heads/lessons/' | while IFS= read -r b; do
    if ! git -C "$1" rev-parse -q --verify "refs/remotes/origin/$b" >/dev/null \
       || [ "$(git -C "$1" rev-list --count "origin/$b..$b")" != 0 ]; then printf '%s\n' "$b"; fi
  done
}

verify_kit() { # C: kit clone current, push access, mirror workflow
  local slug behind conc ul
  if ! git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1; then warn "kit is not a git clone: update with install.sh is off"; return 0; fi
  ok "kit is a git clone"
  if git -C "$HERE" fetch -q origin 2>/dev/null; then
    behind="$(git -C "$HERE" rev-list --count "HEAD..@{u}" 2>/dev/null || echo 0)"
    if [ "$behind" = "0" ]; then ok "kit up to date with origin"; else warn "kit is $behind commit(s) behind: run $HERE/install.sh"; fi
  else warn "cannot reach kit origin (offline?)"; fi
  ul="$(unpushed_lessons "$HERE")"
  if [ -n "$ul" ]; then
    warn "unpushed stack lessons on $(printf '%s\n' "$ul" | grep -c .) branch(es) in $HERE ($(printf '%s' "$ul" | tr '\n' ' ' | sed 's/ $//')): push each (git push -u origin <branch>) and open a PR; a fresh clone would lose them"
  else ok "no unpushed stack lessons in the kit clone"; fi
  local st="${XDG_STATE_HOME:-$HOME/.local/state}/agent-stack/last-update" au age since
  au="$("$BIN_DIR/agent-stack-update" --status 2>/dev/null | sed -n '1s/^auto-update: //p')"
  case "$au" in
    systemd|cron)
      since="$st"; [ -f "$st" ] || since="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/update-args"   # no run yet: count from --enable
      age=$(( $(date +%s) - $(stat -c %Y "$since" 2>/dev/null || date +%s) ))
      if [ ! -f "$st" ] && [ "$age" -le 691200 ]; then ok "auto-update on ($au), no run yet$(sed 's/^[^ ]* /, last skip: /' "${st%update}skip" 2>/dev/null)"
      elif [ "${AGENT_STACK_RUN:-}" != auto-update ] && grep -qs ' fail ' "$st"; then warn "auto-update: last run failed: $(cut -d' ' -f3- "$st")"
      elif [ "$age" -gt 691200 ]; then warn "auto-update: no successful run in 8 days (see agent-stack-update --status): agent-stack-update --run --force"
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
  local want=(superpowers@superpowers-dev ponytail@ponytail i-have-adhd@i-have-adhd diagram-design@diagram-design)
  [ "$WITH_TOB" = "1" ] && want+=(differential-review@trailofbits insecure-defaults@trailofbits supply-chain-risk-auditor@trailofbits)
  for p in "${want[@]}"; do
    if grep -q "$p" <<<"$plugins"; then ok "plugin $p"; else bad "plugin $p"; fi
  done
  local m pins=("superpowers-dev=$SUPERPOWERS_REF" "ponytail=$PONYTAIL_REF" "i-have-adhd=$ADHD_REF" "diagram-design=$DIAGRAM_REF")
  [ "$WITH_TOB" = "1" ] && pins+=("trailofbits=$TOB_REF")
  for m in "${pins[@]}"; do
    case "$(market_ref "${m%%=*}")" in
      "${m#*=}") ok "marketplace ${m%%=*} pinned (${m#*=})" ;;
      "?") warn "marketplace ${m%%=*}: pin unknown (no known_marketplaces.json entry)" ;;
      *) bad "marketplace ${m%%=*} not at pin ${m#*=}: rerun $HERE/install.sh" ;;
    esac
  done
  for p in "graphify@graphify" "ecc@" "mattpocock-skills@" "superpowers@claude-plugins-official" "static-analysis@trailofbits" "gh-cli@trailofbits"; do
    if grep -q "$p" <<<"$plugins"; then bad "must NOT be installed: $p"; else ok "absent: $p"; fi
  done
  chk "rtk works (rtk gain)"   rtk gain
  chk "graphify CLI"           graphify --help
  chk "graphify skill $GRAPHIFY_REF" grep -qx "Graphify-Labs/graphify@$GRAPHIFY_REF" "$CLAUDE_DIR/skills/graphify/.agent-stack"
  chk "graphify hooks: 3, no MCP rule" jq -e '([.hooks[][].hooks[] | (.command // "") | select(contains("graphify\" hook-guard"))] | length == 3)
    and ((.permissions.deny | index("mcp__plugin_graphify_graphify")) == null)' "$CLAUDE_DIR/settings.json"
  chk "gitleaks $GITLEAKS_V"   tool_is gitleaks "$GITLEAKS_V"
  chk "osv-scanner $OSV_V"     tool_is osv-scanner "$OSV_V" --version
  chk "opengrep $OPENGREP_V"   tool_is opengrep "$OPENGREP_V" --version
  chk "lefthook $LEFTHOOK_V"   tool_is lefthook "$LEFTHOOK_V"
  chk "zizmor $ZIZMOR_PY"      tool_is zizmor "$ZIZMOR_PY" --version
  if is_musl; then ok "Chromium: skipped on musl"; elif ! chromium_on; then warn "Chromium off (--no-chromium)"
  else chk "Chromium for e2e and Playwright MCP (install.sh --install-prereqs if missing)" chromium_ok; fi
  chk "agent-project-init"     test -x "$BIN_DIR/agent-project-init"
  chk "agent-lessons"          test -x "$BIN_DIR/agent-lessons"
  chk "stack lessons inbox"    test -f "$CLAUDE_DIR/agent-stack/lessons-inbox.md"
  chk "agent-token-usage"      test -x "$BIN_DIR/agent-token-usage"
  chk "agent-headless-check"   test -x "$BIN_DIR/agent-headless-check"
  chk "agent-mcp-share"        test -x "$BIN_DIR/agent-mcp-share"
  # shared MCP servers (decision 55): prints nothing and passes when none was added
  chk "shared MCP servers answer" "$BIN_DIR/agent-mcp-share" status
  chk "agent lean-worker"      test -f "$CLAUDE_DIR/agents/lean-worker.md"
  chk "agent-hiccups"          "$BIN_DIR/agent-hiccups" triggers
  chk "agent-clean"            "$BIN_DIR/agent-clean" --help
  ok "$("$BIN_DIR/agent-token-usage" --status 2>/dev/null | head -1) (opt-in: install.sh --token-report)"
  local sk=(grilling domain-modeling grill-with-docs deployment-patterns canary-watch lesson token-cost)
  [ "$WITH_RETRO" = "1" ] && sk+=(retro writing-for-agents)
  [ "$WITH_ICM" = "1" ] && sk+=(icm-architect)
  for s in "${sk[@]}"; do chk "skill $s" test -f "$CLAUDE_DIR/skills/$s/SKILL.md"; done
  verify_rules
  verify_output_style
  if image_fit_ok; then ok "agent-image-fit shrinks a big picture"
  else warn "agent-image-fit does not work: big pictures cost full tokens; run $HERE/install.sh"; fi
  [ "$WITH_HICCUP_HOOKS" = "1" ] && chk "hiccup hooks (3, async)" jq -e '[.hooks[]?[]?.hooks[]? | select((.command // "") | contains("bin/agent-hiccups")) | select(.async == true)] | length == 3' "$CLAUDE_DIR/settings.json"
  chk "agent-cpu-gate"         grep -q '^cpu: ' <<<"$("$BIN_DIR/agent-cpu-gate" status 2>&1 || true)"
  chk "CPU gate hooks (agents, commands, first message)" jq -e '[.hooks.PreToolUse[]?, .hooks.UserPromptSubmit[]? | select(.hooks[]?.command // "" | contains("bin/agent-cpu-gate")) | .matcher // "prompt"] == ["Agent|Workflow|Bash", "prompt"]' "$CLAUDE_DIR/settings.json"
  chk "secret guard hook (Bash)" jq -e '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]?.command | select(contains("bin/agent-secret-guard"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "wait guard hook (Bash)" jq -e '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]?.command | select(contains("bin/agent-wait-guard"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "wait guard denies a polling loop" grep -q '"deny"' <<<"$(printf '{"tool_name":"Bash","tool_input":{"command":"until grep -q x f; do sleep 1; done"}}' | AGENT_WAIT_GUARD=1 "$BIN_DIR/agent-wait-guard" 2>&1)"
  chk "wait guard denies a kill by text" grep -q '"deny"' <<<"$(printf '{"tool_name":"Bash","agent_id":"verify","tool_input":{"command":"pkill -f x"}}' | AGENT_WAIT_GUARD=1 "$BIN_DIR/agent-wait-guard" 2>&1)"
  chk "call cap hook (all tools)" jq -e '[.hooks.PreToolUse[]? | select(.matcher == "*") | .hooks[]?.command | select(contains("bin/agent-call-cap"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "call cap denies a subagent past its cap" grep -q '"deny"' <<<"$(d="$(mktemp -d)"; for _ in 1 2; do printf '{"agent_id":"verify"}' | XDG_STATE_HOME="$d" AGENT_CALL_CAP=1 "$BIN_DIR/agent-call-cap"; done 2>&1; rm -rf "$d")"
  chk "call cap lets the report call pass" test -z "$(d="$(mktemp -d)"; for t in Read SubagentHandback; do printf '{"agent_id":"verify","tool_name":"%s"}' "$t" | XDG_STATE_HOME="$d" AGENT_CALL_CAP=1 "$BIN_DIR/agent-call-cap"; done 2>&1; rm -rf "$d")"
  chk "shot guard refuses a full-page picture" shot_guard_ok "$CLAUDE_DIR/settings.json"
  chk "secret guard denies ~/.ssh" grep -q '"deny"' <<<"$(printf '{"tool_name":"Bash","tool_input":{"command":"cat ~/.ssh"}}' | AGENT_SECRET_GUARD=1 "$BIN_DIR/agent-secret-guard" 2>&1)"
  chk "context nudge hook once" jq -e '[.hooks.UserPromptSubmit[]?.hooks[]?.command | select(contains("bin/agent-context-nudge"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "context nudge on every tool call" jq -e '[.hooks.PostToolUse[]? | select(.matcher == "*") | .hooks[]?.command | select(contains("bin/agent-context-nudge"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "context gate refuses an edit over the limit" grep -q '"deny"' <<<"$(d="$(mktemp -d)"; echo '{"type":"assistant","message":{"usage":{"input_tokens":300000}}}' > "$d/t"; printf '{"hook_event_name":"PreToolUse","tool_name":"Edit","tool_input":{"file_path":"/x/a.py"},"transcript_path":"%s"}' "$d/t" | AGENT_CONTEXT_GATE=250000 "$BIN_DIR/agent-context-nudge" 2>&1; rm -rf "$d")"
  chk "context gate before dispatch, edits and session start" jq -e '[.hooks.PreToolUse[]? | select(.matcher == "Agent|Workflow|Bash|Edit|Write|ExitPlanMode|mcp__ccd_session__start_session") | .hooks[]?.command | select(contains("bin/agent-context-nudge"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "MAIN.md hook once"     jq -e '[.hooks.SessionStart[]?.hooks[]?.command | select(contains("agent-stack/MAIN.md"))] | length == 1' "$CLAUDE_DIR/settings.json"
  chk "token env"              jq -e '.env.PONYTAIL_MAP == "0" and .env.GRAPHIFY_HOOK_NUDGE_CAP == "1"' "$CLAUDE_DIR/settings.json"
  chk "CLAUDE.md imports RTK.md" grep -q "^@RTK.md" "$CLAUDE_DIR/CLAUDE.md"
  chk "settings env"           jq -e '.env.PONYTAIL_QUIET_STARTUP == "1"' "$CLAUDE_DIR/settings.json"
  chk "deny rules (Read, Edit)" jq -e --argjson d "$PERM_DENY" '[$d[] as $x | (.permissions.deny | index([$x]))] | all' "$CLAUDE_DIR/settings.json"
  chk "carve-out after rule"   jq -e '(.permissions.deny | index(["Read(!**/.env.example)"])) > (.permissions.deny | index(["Read(**/.env.*)"]))' "$CLAUDE_DIR/settings.json"
  chk "all Bash allowed"       jq -e '.permissions.allow | index(["Bash"]) != null' "$CLAUDE_DIR/settings.json"
  chk "no agent-guard hook"    jq -e '[.hooks.PreToolUse[]?.hooks[]?.command | select(contains("agent-guard"))] | length == 0' "$CLAUDE_DIR/settings.json"
  if jq -e '.sandbox.enabled == true' "$CLAUDE_DIR/settings.json" >/dev/null 2>&1; then
    warn "sandbox.enabled is true (yours): the kit runs with no sandbox (decision 31)"
  else ok "no Bash sandbox (decision 31)"; fi
  local aw; aw="$(jq -r '.autoCompactWindow // "none"' "$CLAUDE_DIR/settings.json" 2>/dev/null)"
  if [ "$aw" != none ]; then ok "auto-compact window $aw"; else warn "no auto-compact window: run ~/agent-stack/install.sh (kit default 800000)"; fi
  local pm; pm="$(jq -r '.permissions.defaultMode // "none"' "$CLAUDE_DIR/settings.json" 2>/dev/null)"
  if [ "$pm" = auto ]; then ok "permission mode auto"
  else warn "permission mode '$pm' (yours): the kit default is auto; set permissions.defaultMode to auto to stop routine prompts"; fi
  local cv cbad=bad; cv="$(claude --version 2>/dev/null | awk '{print $1}')"
  in_container && cbad=warn   # distro CI: report, do not fail
  if version_ge "${cv:-0}" "$CLAUDE_MIN"; then ok "claude $cv (>= $CLAUDE_MIN)"; else "$cbad" "claude ${cv:-none} (want >= $CLAUDE_MIN): claude update"; fi
  chk "fnox $FNOX_V"           tool_is fnox "$FNOX_V" --version
  chk "agent-secrets"          test -x "$BIN_DIR/agent-secrets"
  if "$BIN_DIR/agent-secrets" doctor >/dev/null 2>&1; then ok "agent-secrets doctor"; else bad "agent-secrets doctor (run it for details)"; fi
  local sc rc=0; sc="$("$BIN_DIR/agent-secrets" scan 2>&1)" || rc=$?
  if [ "$rc" = 0 ]; then ok "no stored secret in transcripts or shell history"
  elif [ "$rc" = 3 ]; then while IFS= read -r l; do case "$l" in WARN*) warn "secret seen: ${l#WARN }" ;; esac; done <<<"$sc"
  else warn "agent-secrets scan failed (run it for details)"; fi
  verify_access
  [ ! -f "$HOME/.ssh/agent-stack-kit" ] || warn "plain kit deploy key ~/.ssh/agent-stack-kit: run agent-lessons push-key (moves it into the store)"
  local n; n="$(grep -oE 'rtk(\\")? hook claude' "$CLAUDE_DIR/settings.json" | wc -l)"
  if [ "$n" -eq 1 ]; then ok "rtk hook appears once"; else bad "rtk hook appears $n times (want 1)"; fi
  chk "rtk hook is the kit's (auto mode: compound commands unchanged)" grep -qF 'agent-stack/rtk-hook/rtk\" hook claude' "$CLAUDE_DIR/settings.json"
  local rh="$HOME/.local/share/agent-stack/rtk-hook/rtk" ev='{"permission_mode":"auto","tool_name":"Bash","tool_input":{"command":"git status%s"}}'
  chk "rtk hook gives rtk's rewrite of a simple command" test "$(printf "$ev" '' | "$rh" hook claude 2>&1)" = "$(printf "$ev" '' | rtk hook claude 2>/dev/null)"
  chk "rtk hook leaves a compound command in auto mode" test -z "$(printf "$ev" ' && git log' | "$rh" hook claude 2>&1)"
  if [ -e "$CLAUDE_DIR/.i-have-adhd-always" ]; then ok "adhd mode: full (flag set)"; else ok "adhd mode: compact"; fi
  log "token audit"
  if "$BIN_DIR/agent-token-audit" --global; then ok "token budgets"; else bad "token budgets (see agent-token-audit output)"; fi
  chk "project template"       test -f "$CLAUDE_DIR/templates/product-brand-project/AGENTS.md"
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
