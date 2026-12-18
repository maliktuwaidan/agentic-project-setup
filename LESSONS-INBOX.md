# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<server>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.

<!-- entries below -->

<!-- from server-28c40e, synced 2026-12-16 -->
- 2026-12-14 | cost | /goal, Stop hook
  What: a goal whose done-condition included the owner's own look kept waking the session after the work was done; each wake-up answered "still waiting".
  Cost: 34 wake-ups, 325 main calls, 85.8M tokens (46% of the session's main tokens); 26 calls and 9.5M in one 7-minute stretch (session transcript).
  Rule: on /goal, rewrite every item only the owner can check into one the session can prove, and once only that item is left say "/goal clear" once and end the turn.
  Promoted 2026-12-14: kit `token-cost` skill section 1 + `MAIN.md` 7 trigger (PR #41, LESSONS-LOG).
- 2026-12-14 | correction | building to a chosen reference design
  What: a UI built from a feature-level plan drew two owner corrections ("different from the layout I chose", "not all elements and effects implemented"); a later element-by-element audit found 57 gaps, 32 major.
  Cost: 212 main calls and 51M main tokens over about 7 h, plus most of that day's subagent tokens (session transcript).
  Rule: before planning a build to a reference design, list every screen x element x state x effect of the reference as the plan's acceptance table, and call it done only after a side-by-side screenshot check per row.
  Promoted 2026-12-14: kit `MAIN.md` 2.9 (PR #41, LESSONS-LOG).
- 2026-12-14 | cost | main session, token-cost skill 1
  What: one session carried 14 owner requests and 5 compactions without a fresh start at any task boundary.
  Cost: 749 main calls, median context 253k, 702 over 150k, 187M tokens (session transcript).
  Rule: when a request is wrapped up and context is over 150k, offer a fresh session that reads only the state file as the first button for the next request.
  Promoted 2026-12-14: kit `MAIN.md` 7 + `token-cost` skill section 1 (PR #41, LESSONS-LOG).
- 2026-12-14 | cost | lean-worker, token-cost skill 2
  What: plan tasks sized per page or phase still ran past the 40-call cap.
  Cost: 37 of 94 agents over 40 calls read 159M of 258M agent tokens; the largest ran 82 calls, 9.0M (session subagent transcripts).
  Rule: split a task that touches more than about 4 files before dispatch, and put a hard 40-call stop with a done/left report in the brief.
  Promoted 2026-12-14: kit `token-cost` skill section 2 + `lean-worker` (PR #41, LESSONS-LOG); frontmatter turn cap untested, not added.
- 2026-12-14 | gotcha | harness, long foreground commands
  What: a foreground command over about 180 s is moved to the background whatever its timeout, so "run the gate in the foreground" in briefs does not hold for a 4.6-min gate. (seen again 2026-12-15, no drop: 7 subagents in one session still hit the 180 s cut, two then polled the result with `until [ -f done ]; do sleep 15; done` loops)
  Rule: briefs say to tee a long check to a file and read its result line after the completion notice; the agent-cost rule that says "foreground with a timeout" is wrong for this harness.
  Promoted 2026-12-15: kit `token-cost` skill section 2 + `lean-worker`: one `timeout 170` wait call per about 170 s, never a bare `until` loop (PR #58, LESSONS-LOG); next scan must show fewer 180 s agent waits.
  Promoted 2026-12-14: kit `token-cost` skill section 2 + `lean-worker` (PR #41, LESSONS-LOG); box rule `agent-cost` (commit 4134c9d).
- 2026-12-14 | cost | project gate template
  What: a gate that runs every check after a cheap one fails, runs the full test suite for docs-only commits, and keeps only the tail of a failed check's output cost a full run per format or size miss and lost a flaky test's name.
  Cost: 35 gate runs, 162 min; 19 docs-only (about 87 min); 5 late cheap failures (23 min) (session transcript).
  Rule: the template gate fails fast on cheap checks, has a docs-only path, stamps a passed tree so a ship can skip a second gate, and prints failing test names and the seed.
  Promoted 2026-12-14: kit `project-template/CODING_STANDARDS.md` rule 7 (PR #41, LESSONS-LOG).
- 2026-12-14 | cost | token-usage agents-over-40
  What: 124 of 431 agents ran over 40 calls (agent-token-usage).
  Cost: 81% of agent tokens; 233k per call after call 40 vs 107k before
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: tightened in PR #41 and #61; another server's last 2 days show 0 of 49 agents over 40 calls. Drop when the source server's next weekly report shows it gone.
- 2026-12-14 | cost | token-usage main-context
  What: main session context median 244k per call (agent-token-usage).
  Cost: 3300 of 3608 main calls read over 150k
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
  Kept 2026-12-16: tightened in PR #61 and the context-nudge hook (PR #72); another server's last 2 days: median 179k, 2264 of 3485 over 150k (65%). Not gone.
- 2026-12-14 | cost | token-usage one-tool-calls
  What: 72% of agent calls carried one tool call (agent-token-usage).
  Cost: each extra call re-reads the context
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days: 64%. Not gone.
- 2026-12-14 | cost | token-usage file-reads
  What: 700 whole-file reads over 5 KB and 81 repeat reads (agent-token-usage).
  Cost: each stays in the context and is re-read on every later call
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days: 31 whole-file reads over 5 KB, 2 repeat reads. Drop when the source server's next weekly report shows a like drop.
- 2026-12-14 | cost | token-usage schema-loads
  What: 31 ToolSearch loads in one session (agent-token-usage).
  Cost: loaded schemas are re-read on every call
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days show no schema-load warning. Drop when the source server's next weekly report shows it gone.
- 2026-12-14 | gotcha | kit tests, arguments
  What: secrets-test and repo-access-test take a second argument (the fnox folder); run without it they stop on "$2: unbound variable" and were reported as real failures.
  Rule: run kit tests with the arguments the CI workflow passes (distro-install.yml), or have each test print its usage line on a missing argument.
  Promoted 2026-12-16: both tests print their usage line and exit 2 on a missing argument (LESSONS-LOG).
- 2026-12-14 | gotcha | project-init release_type
  What: re-running agent-project-init rewrote .agent-stack.json release_type from simple to the newly detected elixir, while the kept release-please-config.json still says release-type simple; the two now disagree.
  Rule: on re-init, keep release_type when release-please-config.json exists (or read it from there), or warn on a mismatch.
  Promoted 2026-12-16: `lib/init-plan.sh` reads release_type from a kept release-please-config.json; `tests/init-settings-test.sh` (LESSONS-LOG).
- 2026-12-15 | gotcha | install chromium, PLAYWRIGHT_BROWSERS_PATH
  What: a server env PLAYWRIGHT_BROWSERS_PATH pointing at a read-only folder (an older Playwright's browsers) made install.sh die with "Chromium download failed" (real error: EACCES mkdir __dirlock); verify then passed on that folder's old headless shell, not the kit's revision.
  Rule: install and verify check that PLAYWRIGHT_BROWSERS_PATH is writable and holds the kit's Chromium revision; name the variable in the fail line.
  Promoted 2026-12-16: `lib/bootstrap-browser.sh` `pw_dir_ok`: install dies naming the variable, verify fails on a read-only folder; `tests/e2e-push-test.sh` (LESSONS-LOG). Revision check not added: install fills a writable folder with the kit's revision.
- 2026-12-15 | hiccup | D7 browser extension, owner sign-in
  What: the owner signed in in a different Chrome window or profile than the one the extension drives; three browser agents in a row landed on the same sign-in page before the session named the exact tab, and each role switch repeated the round.
  Cost: 4 owner waits, 1374 s; one extra agent run; 1 session (agent-hiccups D8)
  Rule: before asking the owner to sign in, name the connected browser and the exact tab title to sign in from; after one agent read lands on a sign-in page, stop and ask, never send another agent the same way.
  Promoted 2026-12-15: server browser rule (owner sign-in row); a project runbook names the tab before a login link.
- 2026-12-15 | gotcha | ccd_pr bind_pr
  What: bind_pr refused a kit pull request ("not a repository this session works in") because the session ran from the home folder, not the kit checkout; seen in 2 sessions.
  Rule: kit PR work starts its session with cwd in the kit checkout; from elsewhere skip bind_pr and read the PR with gh.
  Promoted 2026-12-15: server working-style rule (kit PR session cwd).
- 2026-12-15 | false-positive | agent-hiccups A3
  What: A3 (same call, same result) flagged `{"advance": true}` task-list updates, which are identical by design: 4 groups of 4 hits in 2 sessions, all false.
  Rule: exclude mcp__ccd_turn__update_plan and mcp__ccd_turn__wrap_up from A3.
  Promoted 2026-12-15: kit `hiccup_rules.py` A3 skips `mcp__ccd_turn__*`, fixture in `tests/hiccups-test.sh` (PR #58, LESSONS-LOG).
- 2026-12-15 | cost | background gates, one per repo
  What: three repos' gates ran as separate background steps; each completion woke the main session for a text-only "Waiting." turn, and the owner asked "is it completed?" after saying not to ask until done.
  Cost: 12 text-only turns, about 4.3M tokens at 150k+ context (agent-hiccups C7)
  Rule: chain the per-repo checks in one background call (or one agent) that reports once, so one notice wakes the session.
  Promoted 2026-12-15: kit `token-cost` skill section 1 (PR #58, LESSONS-LOG).
- 2026-12-16 | hiccup | C7 subagent and child-session notices
  What: builders that background their own gate or commit, and child sessions that end interim turns ("waiting", "Monitor armed") or SendMessage their owner question to the parent, woke the parent at 150-420k context for text-only "still waiting" or relay turns; about 70 such wakes across 9 sessions, one session alone about 40M tokens. Covers more than the per-repo gate entry above.
  Cost: about 12,000 s of idle wakes, about 60M tokens, 9 sessions (agent-hiccups C7, audited 2026-12-16)
  Rule: builder briefs run their own checks in one wait call and report once; a child session asks the owner at its own turn end, never via the parent; the parent answers an interim notice with one line and no tool call.
  Promoted 2026-12-16: kit `token-cost` skill section 2 (PR #61); C7 now skips turn-ending answers (PR #63).
- 2026-12-16 | hiccup | B4 cross-session coordination
  What: a parent ran an owner sudo step a child had asked about without telling the child, the child ran it again (owner typed the password twice); a second session opened duplicate PRs for work whose PRs were still open; an owner rule given to the parent ("reuse existing tokens, delete none") never reached a child, so the owner interrupted to repeat it; a parent removed a child's worktree while the child was active.
  Cost: 2 extra owner sudo or interrupt rounds, 3 duplicate PRs, 5 sessions (agent-hiccups, audited 2026-12-16)
  Rule: before a repo or owner step, list linked sessions and open PRs; forward each new owner rule verbatim to every running child; when acting on a child's pending ask, SendMessage the child that it is done; any session re-checks target state before an owner sudo step.
  Promoted 2026-12-16: kit `token-cost` skill section 1, "Linked sessions" row (PR #61).
- 2026-12-16 | hiccup | A1 ccd_turn tools, PreToolUse hook timeout
  What: wrap_up or update_plan hit "PreToolUse hook did not respond before its timeout" (30 s); sessions retried the identical call up to 3 times, and one closing message then skipped the required reply shape, drawing an owner correction.
  Cost: about 400 s, about 4M tokens, 6 sessions (agent-hiccups A1/A2)
  Rule: after one hook timeout on a ccd_turn tool, do not retry it that turn; write the closing message in the full reply shape.
  Promoted 2026-12-16: kit `token-cost` skill section 6 (PR #61).
- 2026-12-16 | hiccup | A1 git worktree remove
  What: `git worktree remove` ran while the shell cwd was inside that worktree; getcwd broke the next 1-3 commands; twice in one session, once after a compaction; a memory note with the exact command shape already existed.
  Cost: about 40 s, about 1.5M tokens, 4 sessions (agent-hiccups A1/A5)
  Rule: remove a worktree only with `git -C <main checkout> worktree remove <wt>` from a cwd outside it; prose did not hold: a guard should refuse it.
  Not a guard: the kit retired its Bash guard hook (decision 31, 2026-12-07); promoted 2026-12-16 as a kit `token-cost` skill section 6 row instead (PR #67).
- 2026-12-16 | hiccup | C10/E3 unmeasured claims in reports
  What: reports stated a wrong kit commit, a wrong branch count, a "cap exists today" that did not exist, and an unproven cause as fact in a retro table; each was found only on an owner "revalidate" or a later failure.
  Cost: 5 owner round trips, 5 sessions (agent-hiccups review C10/E3)
  Rule: every count, hash or "exists" claim in a report or design round comes from a command run in that turn; an unproven cause is labelled a hypothesis.
  Promoted 2026-12-16: kit `token-cost` skill section 7 (PR #61); self-retraction trigger C11 (PR #64).
- 2026-12-16 | hiccup | /goal judge pulls in out-of-scope work
  What: the goal Stop-hook judge read "Finding (surfaced)" and "Not re-checked" lines as unmet; the session withdrew its own task card and did the extra fix in-session (about 70 min past the goal; owner: "what taking it so long"); in another session the judge restarted work at 351k context.
  Cost: about 4,100 s, about 15M tokens, 2 sessions (agent-hiccups review C9/D6)
  Rule: under /goal, list items outside the goal text as "out of goal scope, carded" and never pull a carded task back in to satisfy the judge.
  Promoted 2026-12-16: kit `token-cost` skill section 1, `/goal` row (PR #61).
- 2026-12-16 | hiccup | owner sudo and credential handovers
  What: a root rollout took 6 owner sudo rounds over about 80 min (precheck, store creds, chmod, setup, log dumps), a chmod 0600 step was missed in two repos, sudo was started in a terminal tab while the owner was away and timed out, "done" replies came while the prompt still waited, and the owner was asked to paste tokens already in the secrets store.
  Cost: about 100 min owner time, 4 sessions (agent-hiccups review D7)
  Rule: list the secrets store and offer reuse before asking for a credential; put every root step in one fail-fast script; start a sudo tab only once the owner says they are at the keyboard; read_terminal before reading its output file.
  Promoted 2026-12-16: kit `token-cost` skill section 7 (PR #61).
- 2026-12-16 | hiccup | deploy switch flipped before acceptance
  What: a deploy-source switch was set to the new local path before its credentials were checked and its acceptance run passed; setup skipped the timer and acceptance failed, leaving a stretch with no deploy path; a second repo repeated it.
  Cost: about 70 min and 20 min with no deploy path, 2 sessions (agent-hiccups review)
  Rule: flip a deploy or traffic switch only after the new path's acceptance run passes.
  Promoted 2026-12-16: kit `project-template/CODING_STANDARDS.md` rule 11 (PR #61).
- 2026-12-16 | hiccup | fan-out before one agent proves its inputs
  What: three sandboxed reviewer agents went out together and all stopped on a token file the sandbox hides, after the same session had noted that the token needs the unsandboxed shell; an earlier session that day had already found the workaround (build review input outside, pass the file).
  Cost: about 4 min, 4 wasted agents, 2 sessions (agent-hiccups review B4/E2)
  Rule: before fanning out N agents, let one show it can reach its inputs; sandboxed agents get secret-derived input built outside the sandbox.
  Promoted 2026-12-16: kit `token-cost` skill section 2 (PR #61); trigger E4 (PR #64).
- 2026-12-16 | hiccup | D5 owner wording
  What: "do 3 times loop review and validation" was run as three 70 s analysis passes ending in "don't build it", and the owner reopened it the same day as a /goal that built the script; an owner email draft came out long though "concise format" had been asked one branch earlier ("make it concise").
  Cost: one reopened task, one redraft, 3 sessions (agent-hiccups review D5)
  Rule: "N loops" means each loop changes something and re-measures, ask if unsure; owner-facing drafts are concise by default.
  Promoted 2026-12-16: kit `token-cost` skill section 7 (PR #61); D2 catches short corrections (PR #64).
- 2026-12-16 | hiccup | B4 fix coverage and loose ends
  What: a component removal missed two render sites listed in its own first search and dropped a date other text still promised (2 extra PRs); a lock fix covered one entry path but not the other (extra PR); a new test passed on the old code; a superseded PR stayed open until the owner asked; a reviewer advisory raised by 2 of 3 reviewers was neither fixed nor listed; a done report offered to "leave" two defects the agent had caused (owner: "No, fix them").
  Cost: 4 extra PRs, 2 owner turns, 4 sessions (agent-hiccups review B4/E2/D2)
  Rule: before done, check off every render site, datum and entry path the change touches, prove the new test fails on the old code, close the superseded PR in the same step, fix or list every reviewer advisory, and fix self-caused defects.
  Promoted 2026-12-16: kit `project-template/CODING_STANDARDS.md` rule 12 (PR #61).
- 2026-12-16 | gotcha | git, rebase of a pushed PR branch
  What: rebasing a pushed PR branch onto a moved main needed a force push, which is denied; the refresh helper refused, so a replacement PR and an owner decision to close the old one followed; merging main into the branch later worked.
  Cost: about 15 min, 2 owner decisions, 1 session
  Rule: once a PR branch is pushed, bring in main by merge, never by a local rebase.
  Promoted 2026-12-16: kit `token-cost` skill section 6 (PR #61).
- 2026-12-16 | cost | startup context
  What: sessions start at 70-92k context before the first prompt (always-loaded rules, MAIN.md, memory index, skill and tool listings), so 150k arrives after a few reads; one skill load (an API reference) adds about 48k in one step.
  Cost: B2 fired in 7-minute sessions; 8+ sessions (agent-hiccups B2)
  Rule: measure the always-loaded context per source and cut it below about 40k; a large reference skill is read by a subagent that returns only the needed facts.
  Promoted 2026-12-16: server rules split into on-demand files, first call 88,965 -> 77,159 tokens (-13.3%, one sample); trigger B3 startup context over 60k (PR #64). 40k is out of reach from server files: system prompt and tool schemas are about 40k alone; remaining cuts are owner settings (plugins, connectors, hooks) and a MAIN.md split (no drop yet).
- 2026-12-16 | gotcha | install.sh in a terminal tab
  What: the kit install waited on an interactive access prompt; run_in_terminal opens a new tab and cannot answer it, and writing the answers file is deny-listed.
  Cost: about 6.5 min, 1 session
  Rule: install.sh and bootstrap read stdin only when a tty is attached, or document running them with `</dev/null` and the answers in env.
  Promoted 2026-12-16: install.sh gives bootstrap the tty only when piped, answers documented in 02-install.md, `tests/install-tty-test.sh` (PR #63).
- 2026-12-16 | false-positive | agent-guard git config read
  What: agent-guard blocked a read-only `git config core.hooksPath` query as "git settings that run programs", in main and 2 subagents.
  Rule: agent-guard allows `git config` reads (no value, `--get`, `--list`).
  Dropped 2026-12-16: agent-guard was retired 2026-12-07 (decision 31); the hit predates that.
- 2026-12-16 | gotcha | shell, jq on an empty file list
  What: `files=$(ls -t */*.jsonl)` came back empty, so `jq ... $files` read stdin and hung 13 min until killed.
  Rule: guard file lists with `[ -n "$files" ] || exit 1` and give jq or grep `</dev/null`.
  Promoted 2026-12-16: kit `token-cost` skill section 6 (PR #61).
- 2026-12-16 | gotcha | headless claude -p in tests
  What: a permission test through headless `claude -p` failed "Not logged in", so the planned check never ran and stayed untested.
  Rule: check the binary is logged in before planning a headless test, else hand the owner the one-line test.
  Promoted 2026-12-16: kit `token-cost` skill section 6 (PR #61).
- 2026-12-16 | gotcha | browser extension vs server localhost
  What: a server-local preview URL was opened in the browser extension, which runs on the owner's machine and cannot reach the server.
  Rule: local previews use the server's headless Chromium; the extension is for public URLs.
  Promoted 2026-12-16: server browser rule (branch not merged yet).
- 2026-12-16 | false-positive | agent-hiccups noisy triggers
  What: audit of 29 sessions: A8 counted run_in_terminal and AskUserQuestion owner waits (4 groups); E1 fired on 17 agent pairs that ran one after another; C7 fired on end-of-turn answers and notification replies; A1 on grep exit 1 or `grep -c` printing 0; A5/A10 on test output holding loopback addresses; A9 on background runs resumed by notifications; B2 counted a rewound session's shared prefix twice and fired on 90k-start short sessions; D2 fired on a task-notification and missed owner prompts sent as queued_command; A1 time included overnight idle gaps.
  Rule: A8 skip owner-wait tools; E1 require overlapping spans; C7 skip turn-ending answers and weight by context; A1 skip no-match greps; A9 skip notification-resumed background runs; B2 dedupe derived-from prefixes and measure growth over start; D2 read queued_command; cap A1 time at the gap to the next event.
  Promoted 2026-12-16: `hiccup_rules.py` (PR #63). Rescan of 49 sessions: A3 4->2, E1 6->2, C7 16->2, B2 32->20; A8 24->25 (remaining hits are real 120 s+ commands); A6 8->8 and A5/A10 loopback: no rule given, left open.
- 2026-12-16 | detector-gap | agent-hiccups
  What: missed hiccups in the 2026-12-16 audit: error text returned with exit 0 (piped through tail or in a loop); more than one PR or ship per owner request, land refused twice; more than 2 review rounds on one PR; self-retraction text ("I was wrong", "correction:"); the same owner sudo step in two linked sessions; an owner rule repeated in a child; short owner corrections ("make it concise", "taking so long"); sibling agents failing on the same first error; a deploy switch set before a failed setup; a goal judge followed by dismiss_task; startup context over 60k; "I would leave" beside a caused finding.
  Rule: new triggers for these signals, thresholds as listed (ships per request 2, review rounds 3, startup context 60k), home G.
  Promoted 2026-12-16 in part: A13 exit-0 error text, B3 startup context, C11 self-retraction, C12 PRs per request, C13 review rounds, E4 same first error (PR #64, `hiccup_more.py`). Left open, need judgment or cross-session links: duplicate owner sudo across sessions, owner rule repeated in a child, deploy switch before a failed setup, goal judge then dismiss_task, "I would leave" beside a caused finding.
- 2026-12-16 | hiccup | seen again (no new cause)
  What: audit of 29 sessions (2026-12-01 to 12-16) found known causes again: no fresh session over 150k at task boundaries in 14 sessions, including 2 after its 2026-12-14 promotion (no drop); agents over 40 calls (up to 119) in 7 sessions, all before that promotion; the 120-180 s foreground cut and polling in 4 sessions, before promotion; the read-only PLAYWRIGHT_BROWSERS_PATH breaking install.sh again on 2026-12-16 (no drop).
  Rule: tighten the fresh-session rule: a session over 150k offers the fresh start before taking the next owner request, not after; recheck the others on the next scan.
  Promoted 2026-12-16: kit `03b-MAIN.md` section 7 and `token-cost` skill section 1 (PR #61); PLAYWRIGHT_BROWSERS_PATH and the others: recheck on the next scan.
- 2026-12-16 | hiccup | cross-repo port of a count change
  What: a change that raised a documented check count was cherry-picked into two sibling repos; the hand-resolved conflicts updated the main count lines, but a report-table row and a prose sentence kept the old number in all three repos. Two reviewer advisories and one extra commit, CI and review round per repo.
  Rule: after a change that moves a documented number, grep the old number across the touched docs and skills of every repo before the first push.
  Promoted 2026-12-16: kit `project-template/CODING_STANDARDS.md` rule 12 (LESSONS-LOG).
- 2026-12-16 | gotcha | install.sh, concurrent runs
  What: two sessions ran install.sh at the same time; each broke the other's source-cache clone (a failed git fetch, then a failed rm), and the third run passed.
  Cost: 2 failed installs, 1 session
  Rule: install.sh takes a lock (flock) on its source cache; until then, one install per machine at a time.
  Promoted 2026-12-16: bootstrap `install_lock`: a second run waits up to 15 min, then fails; `tests/install-tty-test.sh` (LESSONS-LOG).
- 2026-12-16 | gotcha | rule promotion, MAIN.md budget
  What: a rule-promotion brief added text to MAIN.md without knowing it was at its 2,200-token budget; CI failed at 2,230, and a rule had to move back out.
  Cost: 1 CI round, 1 session
  Rule: before adding MAIN.md text, measure `wc -c 03b-MAIN.md` against the budget (about 7,921 characters) and prefer a token-cost row.
  Promoted 2026-12-16: `tests/token-audit-test.sh` checks `03b-MAIN.md` against the `MAIN_RULES` budget in the lint job, run locally in seconds (LESSONS-LOG).

<!-- from server-28c40e, synced 2026-12-16 -->
- 2026-12-16 | hiccup | A8/A9 CI wait in a main session
  What: two side sessions each shipped kit PRs by starting `gh pr checks --watch` in the background, then waiting on it in repeated 170 s foreground wait calls (14 and 11 slow calls), then merging in a separate call; `agent-forge pr land N` was installed and not used, and the 170 s chunk wait meant for subagents was applied in the main session.
  Cost: 4538 s, 14.3M tokens, 2 sessions (agent-hiccups A8)
  Rule: a main session ships a PR with one `agent-forge pr land N` call and waits for its completion notice; 170 s chunk waits are for subagents only.
  Promoted 2026-12-16: kit `token-cost` section 3 ship-tail row (PR #69), with a chained `gh` fallback where `agent-forge` is not set up (no repo was set up on that server); next scan must show fewer A8/A9 CI waits.
- 2026-12-16 | gotcha | agent-hiccups done
  What: a session started in a worktree was indexed under the worktree's slug, and again under the main repo's slug after the worktree was removed; `done` marks only the first index `find()` returns, so the audited session stays in `pending` and its hits count twice in `triggers`.
  Cost: 2 audited sessions still pending after `done`, which can't be cleared from the CLI
  Rule: `done` marks the session in every index that holds it (test: same id in two slug indexes, both audited after one `done`).
  Promoted 2026-12-16: `hiccups.py` `done` marks every index, test in `tests/hiccups-test.sh` (PR #69). Not fixed: `triggers` still counts such a session twice.

<!-- from server-28c40e, synced 2026-12-16 -->
- 2026-12-16 | hiccup | B2 long session kept for new requests
  What: one main session took about 15 owner requests (retro, promotions, lands, merges, syncs, a second retro, two kit fixes, setup) after its context passed 150k, with one compaction and no fresh-session offer, although `token-cost` section 1 and MAIN section 7 ask for that offer (seen again 2026-12-16).
  Cost: 184 main calls, 40.5M tokens read, 298 min wall, 1 session (agent-hiccups B1/B2)
  Rule: a prose rule did not hold; a hook at each new owner prompt that reads the last context size and, over 150k, adds one line "context Nk: offer a fresh session first".
  Promoted 2026-12-16: `agent-context-nudge` UserPromptSubmit hook (31-47 ms per prompt, warm), wired by bootstrap and checked in verify, plus a `token-cost` section 1 pointer (PR #72); next `agent-token-usage` must show fewer calls past 150k.
- 2026-12-16 | detector-gap | agent-hiccups
  What: a background ship command chained the merge after the CI wait with `;` instead of `&&`, so the merge ran after failed checks; only branch protection refused it. No trigger fired.
  Rule: new trigger: one Bash command that has a checks wait (`pr checks`, `--watch`) followed by a merge (`pr merge`, `pr land`) joined by `;` or a newline, threshold 1, home G; severe, so promote on first sight.
  Promoted 2026-12-16: trigger A14 in `hiccup_more.py`, cases in `tests/hiccups-test.sh` (PR #72). Known false alarm: a command that only quotes such text.
- 2026-12-16 | gotcha | git worktree remove from inside it
  What: a worktree was removed while the Bash tool's cwd was inside it; the next command was refused because the cwd no longer existed and had to be sent again.
  Cost: 1 extra call at about 200k context, 1 session
  Rule: before `git worktree remove`, send one command that `cd`s out of the worktree (or start the next command with an absolute `cd`).
  Promoted 2026-12-16: `token-cost` section 6 row (PR #72).

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-16 | hiccup | D4 secret-read guard, command substitution
  What: An agent read a credential file into a shell variable with `var=$(<reader> <credential file>)`; the server's read guard denies the plain `<reader> <credential file>` but still lets the assignment form through (probed 2026-12-16 on a missing path).
  Cost: 1 session; an owner rule (never read secret values) broken, no time lost (agent-hiccups)
  Rule: a secret-read guard checks the verb of every command inside `$(...)` and backticks, not only each segment's first word.
  Status: fixed in this server's own guard 2026-12-16: it judges each `$(...)` and backtick body, treats `$(< file)` as a read, and skips single-quoted and escaped text. The kit's core guard may have the same gap.
  Triage 2026-12-16: the kit shipped no Bash guard; its credential paths relied on `Read()` deny rules. A clean probe (headless, no user settings, a `Read()` deny on a test folder) corrects the first triage note: Claude Code denies plain `cat`, `head`, `base64` and `cp` of the folder but not `x=$(cat <file>)`, `python3 -c open(...)` or `grep -r` above it, and with the kit's RTK hook plain `cat` gets through too (RTK rewrites it to `rtk read` and returns `allow`, which skips Claude Code's own check).
  Promoted 2026-12-16: kit `agent-secret-guard` PreToolUse Bash hook, rules read from the `Read()` denies, decision 45; all 7 probe reads denied; `tests/secret-guard-test.sh` (LESSONS-LOG).

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-16 | tool | Playwright browser cache drift
  What: the page-look script failed with "Executable doesn't exist ... chromium_headless_shell-1228" while the cache held only build 1255; the pinned @playwright/test needed its own build.
  Rule: on that error, run `npx playwright install chromium --only-shell` from the browser-test package dir (the pinned version), never upgrade the pin to match the cache.
  Dropped 2026-12-16: a server's own browser-test script; the kit's generated `scripts/e2e-push.sh` already runs `npx playwright install chromium` for the repo's pinned version before each run (LESSONS-LOG).
- 2026-12-16 | correction | differential-review on security-trigger work
  What: the secret-read guard (decision 45) was merged with differential-review skipped for cost; the review run after the merge found a High bypass (a `#` comment line hid every later read) plus 5 Medium gaps, so a second PR was needed.
  Cost: 1 extra PR, 3 extra CI runs (about 20 to 30 min each), the guard live with the High hole for about 2 h (session transcript).
  Rule: on security-trigger work run differential-review before the merge (MAIN.md section 3), never defer it for cost.
  Promoted 2026-12-16: kit `token-cost` skill section 4 (LESSONS-LOG); `MAIN.md` is at its budget (2,199 of 2,200).
- 2026-12-16 | gotcha | `agent-secret-guard` parser, shlex
  What: the guard turned new lines into `;` and parsed with shlex, whose default `commenters` is `#`, so an unquoted `#` (a comment line, `a#b`, `${#arr}`) hid the rest of the command from the check.
  Rule: when a command is tokenized with shlex for a security check, set `commenters = ""` and test a comment line followed by a protected read (fixed in kit PR #77).
  Promoted 2026-12-16: `secret-guard.py` sets `commenters = ""`, comment-line case in `tests/secret-guard-test.sh` (PR #77); general rule in `token-cost` section 6, Bash guards row (LESSONS-LOG).
- 2026-12-16 | gotcha | headless permission probe (`claude -p`)
  What: probing Read() deny rules with fixture names like `cred/token.txt` made the model refuse on its own (user CLAUDE.md rules), so refusals looked like denials; and a hook that reads settings from disk does not see rules passed with `--settings`.
  Rule: probe with neutral fixture names, `--setting-sources project`, and score only `permission_denials`; pass a hook its own rules file (`CLAUDE_CONFIG_DIR=<dir>` in the hook command).
  Promoted 2026-12-16: kit `token-cost` section 6, headless `claude -p` row (LESSONS-LOG).
- 2026-12-16 | hiccup | Bash guard false positives
  What: the first secret-read guard denied 81 of 2,072 distinct Bash commands from 3 days of real sessions (quote-blind splitting, `*.key` matching jq's `.key`, `ssh -i`); replaying the same history after fixes brought it to 11 of 2,888, all real reads or text-only mentions.
  Rule: before shipping or changing a PreToolUse Bash guard, replay recent transcript Bash commands through it and classify every deny; keep the replay count in the PR.
  Promoted 2026-12-16: kit `token-cost` section 6, Bash guards row (LESSONS-LOG). No replay script yet: build one if a second guard change needs it.
- 2026-12-16 | gotcha | live `agent-secret-guard`, verification commands and subagent fixtures
  What: once installed, the guard refused the session's own checks whose command text named a protected path (`printf '{...cat ~/.ssh...}' | guard`), and a subagent could not write fixtures naming protected folders from Bash.
  Rule: write hook-event JSON and fixtures with the Write tool and pipe the file in; give subagents stand-in names for protected folders in fake-HOME tests.
  Promoted 2026-12-16: kit `token-cost` section 6, Bash guards row (LESSONS-LOG).
- 2026-12-16 | hiccup | kit CI, openSUSE Leap 15.6 install job
  What: the Leap 15.6 job failed 3 of 5 runs in one day on mirror errors (zypper exit 106 "Failed to retrieve new repository metadata", then the 30-minute job timeout), which turned the `gate` check red on two PRs with no kit change at fault.
  Cost: 3 re-runs, 2 merges held about 1 to 2 h (session transcript).
  Rule: retry `zypper refresh` with a backoff in the Leap install step (or treat exit 106 as a mirror outage) so a distro mirror outage does not block kit merges.
  Kept 2026-12-16, owner decision: the logs show each failing repo hung 3 to 5 min on a curl timeout (Leap: 3 update repos, about 14 min, then the 30-min job limit; Tumbleweed: OSS repo skipped, exit 104), so a retry adds time and does not fix it. Options: prune the unused openSUSE repos in `tests/distro.sh`, or let the openSUSE jobs not fail `gate`. Every run since 07:19 UTC passed. (seen again 2026-12-16: the Leap job timed out on #80, a re-run passed)
  Promoted 2026-12-16 (owner chose pruning): `tests/distro.sh` keeps only repo-oss on openSUSE; every kit package installed from it alone (Leap 15.6: 87 in 27 s, Tumbleweed: 98 in 16 s) (LESSONS-LOG). A Tumbleweed repo-oss outage can still fail the job.

<!-- from server-b9f5f3, synced 2026-12-17 -->
- 2026-12-17 | detector-gap | scripts/check-file-size.sh (agent-project-init)
  What: a database schema dump that the framework regenerates (pg_dump output, no "@generated" header) is classified as code by its .sql extension, sits in the size baseline, and any schema change grows it, so the pre-commit size check refuses every schema change with no legal fix (the baseline must not be edited, the dump cannot be split).
  Rule: the generator's is_code() must skip schema dumps (e.g. */structure.sql, */schema.sql, db/schema.rb) as generated output, like lockfiles.
  Promoted 2026-12-17: `project-template/scripts/check-file-size.sh` `is_code()` skips `structure.sql`, `schema.sql`, `db/schema.rb`; `tests/security-schedule-test.sh` (LESSONS-LOG).
- 2026-12-17 | hiccup | A13 branch lifecycle script, abandon step
  What: a docs branch whose one commit reached the default branch by cherry-pick was refused by the abandon step as "not merged" (exit 0, refusal text); the agent proved a zero diff by hand, deleted the branch locally and on the remote by hand, then re-ran abandon to clear its state.
  Cost: about 3 extra calls, 1 session (agent-hiccups)
  Rule: the abandon step should treat a branch as merged when `git cherry <default> <branch>` lists no `+` commits, and exit non-zero when it refuses.
  Dropped 2026-12-17 (owner approved): the branch script belongs to a server's own frozen engine, not the kit (LESSONS-LOG).
- 2026-12-17 | hiccup | D4 token-cost ship over 150k
  What: one session ran recon, grill, plan, TDD build, owner SQL handoff, release and prod verify in one context: 75k at start, 226k by the release, auto-compacted at 245k; the existing rule to clear or hand the ship to one agent over 150k was not applied. (seen again 2026-12-17: a child session built, shipped and shipped a fix release at 172k to 258k, 113 main calls, 22.1M tokens) (seen again 2026-12-17: a child session shipped a fix to prod, auto-compacted at 208k, then took the owner's next request at 205k although the prompt hook said to offer a fresh session first; 83 main calls, 12.6M tokens)
  Cost: 147 main calls, 25.7M tokens read, 1 session (agent-hiccups)
  Rule: at the plan-approved boundary write the state file and offer a fresh session for build and ship, before the first build call.
  Promoted 2026-12-17 with the B2 entry below: `agent-context-nudge` blocks the first prompt over 200k once per session; `token-cost` 1 (LESSONS-LOG).
- 2026-12-17 | hiccup | A8 main-session waits on background jobs
  What: (seen again 2026-12-17: 3 more `timeout 170 sh -c 'until grep ...'` waits on a test run, a deploy and a CI watch in another main session, 1313 s, 12.7M tokens) the main session waited on its own background CI watch and deploy with foreground `until grep ...; sleep 10` loops (190 s and 242 s) instead of ending the turn and letting the completion notice wake it.
  Cost: 380 s, 2.15M tokens, 1 session (agent-hiccups)
  Rule: after starting a background job in the main session, end the turn with one line; never wrap its output file in a wait loop.
  Promoted 2026-12-17: `agent-wait-guard` (`wait-guard.py`, PreToolUse on Bash, main session only via a missing `agent_id`), `tests/wait-guard-test.sh`; `token-cost` 3 (LESSONS-LOG).
- 2026-12-17 | hiccup | C10 release merged before the pre-merge review pass
  What: a feature was merged and released on green tests and CI alone; the owner's standing rule to run an independent review pass before the merge was skipped, and the review run after the release found 2 defects (a failed admin save blanked stored data; a fallback gate hid valid text), so a second release followed. (seen again 2026-12-17: a test-only fix set was merged to prod with 0 agent calls, no review pass; no defect found afterwards)
  Cost: 1 extra release cycle, about 15 min, 1 session
  Rule: dispatch the independent review agent on the branch diff before the release command, every time, even when the owner says "release it".
  Promoted 2026-12-17: `token-cost` 3 ship tail (LESSONS-LOG).
- 2026-12-17 | hiccup | D4 release chain piped through tail
  What: a fail-fast release chain (CI watch && merge && deploy) piped each step through `tail`, so a red CI would still have merged; caught and stopped before the merge, re-run with pipefail. An owner rule on pipes and exit codes already existed.
  Cost: 2 extra calls, 1 session
  Rule: in any `&&` chain that gates a merge or deploy, set `-o pipefail` and pipe nothing; read the log afterwards.
  Promoted 2026-12-17: `token-cost` 6 shell line (LESSONS-LOG).
- 2026-12-17 | hiccup | A tool surprise, task-list and wrap-up tools
  What: the app's task-list and wrap-up tools both failed with "PreToolUse hook did not respond before its timeout (host client may be unreachable)"; the session went on without them, so the owner saw no task list and no next-step box for that turn.
  Cost: 2 failed calls, 1 session
  Rule: on that error, do not retry; put the recap and the open question in the closing message instead.
  Dropped 2026-12-17 (owner approved): already `token-cost` 6 "Desktop task tools" since 2026-12-16 (LESSONS-LOG).
- 2026-12-17 | detector-gap | agent-hiccups
  What: C2 "checks failed" fired on two recon commands whose only non-zero exit was a `grep` with no match (exit 1); no check had failed.
  Rule: C2 should skip a Bash call whose last command is `grep`/`rg` and whose exit is 1 with no stderr; home G.
  Promoted 2026-12-17 with the A1 E4 false-positive below: `hiccup_rules.py` sets no error flag for exit 1 of a last `grep`/`rg`/`diff`/`cmp`, or an empty exit 1 of a chain with `grep`; `tests/hiccups-test.sh` (LESSONS-LOG).

<!-- from server-b9f5f3, synced 2026-12-17 -->
- 2026-12-17 | hiccup | B2 session context
  What: one session took about 8 follow-up requests (translate, two extra fixes, a move, two prod releases, a hand-off) past 150k context, auto-compacted at 287k, and never offered a fresh session at a request boundary (seen again 2026-12-17; the rule already exists in token-cost section 1).
  Cost: 156 main calls, 36.8M tokens read, 1 session (agent-hiccups)
  Rule: the context nudge hook should make the offer blocking at a request boundary over 200k, since a reminder line alone was ignored again.
  Promoted 2026-12-17: `context-nudge.py` blocks once per session over `AGENT_CONTEXT_BLOCK` (200k, 0 = off), `tests/context-nudge-test.sh`; `token-cost` 1 (LESSONS-LOG).
- 2026-12-17 | hiccup | A8 C2 shared-box heavy runs
  What: several sessions ran full suites, deploy preflights and CI on one small box at once (load up to 72); a dev deploy preflight and a branch CI run failed on timeouts and a third run was cancelled, and each session's own load check could not see the others' planned runs.
  Cost: 1000 s in slow commands, 281 s in failed checks, 17M tokens, 1 session (agent-hiccups)
  Rule: heavy runs (full suite, preflight, release) take one machine-wide lock with a queue, not a per-session load check.
  Promoted 2026-12-17: `agent-cpu-gate run -- <cmd>` (flock queue, `AGENT_HEAVY_LOCK`, `AGENT_HEAVY_WAIT`), `tests/cpu-gate-test.sh`; `token-cost` 3. CI jobs on the same box do not take the lock yet (LESSONS-LOG).
- 2026-12-17 | hiccup | C10 child session report
  What: a child session's final report said a commit was held for a later release while it had already been merged and released about two hours earlier; the parent caught it only by re-reading git and CI before acting.
  Cost: 4 calls, about 1.2M tokens, 1 session (agent-hiccups)
  Rule: a report that states a held or pending state re-reads that state (git, CI) in the same turn, and a parent re-checks a child's held or pending claim before relaying it.
  Promoted 2026-12-17: `token-cost` 7 reports line (LESSONS-LOG).
- 2026-12-17 | false-positive | agent-hiccups A1 E4
  What: a read-only structure check that prints a diff and exits 1 by design counted as tool errors in 4 translation subagents, and E4 read those exits as agents failing on a first error.
  Rule: a check script used in briefs exits 0 and prints PASS or FAIL lines, so A1 and E4 only see real errors.
  Promoted 2026-12-17 in part, with the C2 entry above: exit 1 of `grep`/`rg`/`diff`/`cmp` is no error for A1, C2, E4. Not adopted: "check scripts exit 0" (exit codes keep their meaning); a custom check script that exits 1 still counts (LESSONS-LOG).
- 2026-12-17 | hiccup | A8 deploy skill browser verify
  What: a deploy skill's post-deploy step ran the whole browser scenario set, which includes an opt-in scenario for a different app; it took 400 s, went red only on that other app's stale spec, and needed a second run of the changed app's scenario to clear the release.
  Cost: 400 s, 1 extra run, 1 session (agent-hiccups)
  Rule: a post-deploy browser check runs only the changed app's scenarios; the opt-in scenarios of other apps never join a default set.
  Dropped from the kit 2026-12-17 (owner approved): the fix is in a server's own deploy skill, done there (LESSONS-LOG).
- 2026-12-17 | hiccup | browser page-check script, copy verification
  What: a multi-URL headless browser check with a text selector to confirm translated headings ran past the 300 s timeout and FAILed one page with "no controls matched, nothing was checked"; curl plus grep on the same pages confirmed the copy in seconds.
  Cost: 406 s, one background job, 13.8M tokens of context read during it (agent-hiccups A8, A13).
  Rule: to confirm server-rendered copy after a deploy, curl the page and grep the HTML; use the headless browser check only for layout, JS or interaction.
  Promoted 2026-12-17: `token-cost` 3 copy-check line (LESSONS-LOG).

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-16 | detector-gap | agent-hiccups pending, `mine()`
  What: `pending --project <kit>` listed 45 sessions indexed under a parent folder's repo slug (none ran in the kit), because `mine()` also accepts a session whose repo folder contains the project (`inside(project, repo)`); `agent-lessons status` then asked for a kit /retro on those sessions.
  Rule: `pending` and `status` count a session for a project only when its repo or cwd is inside the project; test: a parent-folder session is not pending for a child repo.
  Promoted 2026-12-17 (owner approved): `hiccups.py` `mine()` drops the `inside(project, repo)` case; `tests/hiccups-test.sh` parent-folder case (LESSONS-LOG).
- 2026-12-16 | tool-surprise | deploy security gate, scheduled scans
  What: a release pipeline passed tests, then its deploy preflight refused: the last scheduled `security.yml` run had failed on a new dependency advisory published that morning. Scans run on a schedule, not on push, so fixing the lockfile did not clear the gate; a manual workflow dispatch of the scan, then of `ci.yml`, did.
  Rule: before a release, read the latest scheduled scan's result; after a lockfile fix, dispatch the scan and wait for it to pass before the release pipeline reaches its preflight.
  Promoted 2026-12-17 (owner approved): `project-template/docs/DEPLOY.md` release step 1 runs the gate before the release push too. `security-gate.sh` already prints the dispatch command (LESSONS-LOG).
- 2026-12-16 | tool-surprise | formatter after a dependency bump
  What: a whole-app run of the out-of-tree format helper reported "already formatted" after a LiveView bump, but CI's `mix format --check-formatted` flagged 10 untouched templates (the new HTML formatter joins inline text differently). Passing the flagged paths explicitly fixed them.
  Rule: after bumping a formatter plugin dependency, run the full lint check (tree-wide format check) before pushing, not the changed-files format helper.
  Dropped 2026-12-17 (owner approved): the format helper is a server's own tool; the kit ships none (LESSONS-LOG).

<!-- from server-b9f5f3, synced 2026-12-17 -->
- 2026-12-17 | gotcha | kit tests, hiccups-test fixtures
  What: new fixtures that repeated one Bash command 3 times tripped A9 (polling) and broke the shared trigger-count assertions.
  Rule: give each repeated call in a hiccups-test fixture a distinct command.
  Dropped 2026-12-17 (owner approved): already a fixture comment at `tests/hiccups-test.sh` (distinct commands, #84) (LESSONS-LOG).
- 2026-12-17 | gotcha | test entry points, background notices
  What: a "--quick" test entry point ran only lint (1 line, exit 0), and a backgrounded test wrapper notified "completed" while its test VM was still running.
  Rule: read the result line (tests passed count) before calling a suite green; wait on an end marker written into the log, not on the completion notice.
  Promoted 2026-12-17 (owner approved): merged into `token-cost` 2 long-checks line (LESSONS-LOG).

<!-- from server-b9f5f3, synced 2026-12-18 -->
- 2026-12-17 | correction | main session, turns that end while a background job or child session runs
  What: In one long goal the user typed "continue until production is deployed" 4 times and "do all recommended" 3 times; each nudge got a text-only reply, and the real wake came from the background-task notice minutes later, so the turn-end was a legitimate wait the user could not see.
  Rule: When ending a turn to wait, make the last line `Waiting on: <task id or session> -> wakes me, nothing for you to do`, and keep that step `in_progress` in the task list; do not add a Stop hook that forces polling (it fights the no-wait-loop hook).
  Promoted 2026-12-18: `MAIN.md` 6.8 (LESSONS-LOG).
- 2026-12-17 | false-positive | agent-hiccups E1 (two agents edited one file)
  What: In one audit E1 fired on subagents that ran one after another; the rule compares whole-thread spans (first to last message of each agent), not the edit calls, so threads that touch in time count as "ran at once" even when their edits never interleaved.
  Cost: part of 9 false alarms in a 10-session audit (source: hiccups audit 2026-12-16); each costs a transcript read to dismiss.
  Rule: E1 fires only when two agents' Edit/Write calls on the same file interleave in time (agent A edits, B edits, A edits again, or the intervals first-edit..last-edit of that file overlap), not their whole threads; one agent resumed under a new id counts once.
  Promoted 2026-12-18: E1 compares edit times per file (`overlaps` in `hiccup_more.py`, LESSONS-LOG).
- 2026-12-17 | false-positive | agent-hiccups A11 (hook blocked or broke)
  What: A11 fired on deliberate guard probes: an agent ran a command that the guard hook is meant to deny, to prove the deny, and the denial is the expected result, not a hiccup. D2 fired on a user's bug report ("does not work") and C3 on an edit that was a TDD red step; both are the same class (intended work read as trouble).
  Cost: the other false alarms of the same 10-session audit (9 of 10 sessions were false alarms in total, across E1, A11, D2, C3); source: hiccups audit 2026-12-16.
  Rule: A11 skips a hook denial when the same turn is a guard test (the command or the preceding prompt names a selftest, probe, deny/allow table or the guard itself) or the agent then reports the denial as the expected result; count only unexpected denials and hook crashes or timeouts. Same pattern for D2 (a bug report as the first prompt of a fix task is the task, not a correction) and C3 (an edit to a test file before its code is the TDD red step).
  Promoted 2026-12-18: `guard_test`, `bug_report` and the C3 red step (`hiccup_more.py`, `hiccup_rules.py`, LESSONS-LOG).
- 2026-12-17 | detector-gap | agent-hiccups scan input
  What: scan globs every transcript folder, including about 105 probe sessions (127 now) whose folder name ends in -scratchpad-<name> (sessions started from a scratchpad cwd to try a hook or a tool). They have no real work, so every trigger on them is noise, and each new probe adds one more session to audit.
  Cost: 105 of the sessions scanned in one audit were probes; hiccups pending lists them next to real work (source: agent-hiccups pending).
  Rule: Skip transcript folders whose name matches *-scratchpad-* (and any session whose cwd is inside a scratchpad dir) in scan and pending, or mark them audited on first sight.
  Promoted 2026-12-18: `PROBE` in `hiccups.py` (LESSONS-LOG).
- 2026-12-18 | hiccup | A8 parallel sessions sharing one repo checkout
  What: A session finished its change while a sibling session held the same checkout on another branch, so it ran two foreground loops (`for i in $(seq 1 28); do <checkout back on default branch and clean?> && break; sleep 20; done`), the first lasting 560 s and timing out with the sibling's branch still checked out.
  Cost: 560 s+ (agent-hiccups A8), tokens not counted by the trigger, 1 session (agent-hiccups)
  Rule: Parallel sessions on one repo each work in their own git worktree, so none waits for a sibling to release the checkout; when a wait is unavoidable, end the turn on the sibling's completion notice instead of polling.
  Promoted 2026-12-18: `token-cost` `gotchas.md` 6 (LESSONS-LOG).
- 2026-12-18 | hiccup | A8 wait guard misses foreground sleep waits
  What: The no-wait-loop hook denied `until grep -q ... log; do sleep 10; done` but let through a `for ... seq ...; do <check>; sleep 20; done` loop (560 s) and a plain `sleep 150; <check>` (hit the 120 s tool timeout and moved to the background), both waiting on state another process would change.
  Cost: about 680 s, tokens not counted by the trigger, 2 sessions (agent-hiccups A8)
  Rule: The wait guard also denies a foreground `sleep N` with N >= 60 and any for/while/until loop whose body sleeps, with the same message (run it in the background, end the turn, the notice wakes you); add both shapes to its test fixture.
  Promoted 2026-12-18: `wait-guard.py` (a loop only from a 10 s sleep up, so short retries pass; LESSONS-LOG).
- 2026-12-18 | hiccup | A11 agent-secret-guard false positive
  What: The secret guard denied, as a read of the protected SSH directory, a `cat <task output>; grep ...; curl ... | tr | grep -oE '<li[^>]*>' | sed 's/<li[^>]*>//; s/^ *//; s/ *$//'` pipeline that names no protected path (twice, then rerun as a shorter command), and in another session a jq/grep over a transcript whose regex text contained the directory name. (seen again 2026-12-18: three subagents ran `cd <home>; grep -iE 'msgid ".*(verif|magic)' <file>`; the quoted `.*` was read as the home glob `~/.*`, which covers the SSH directory: 6 denials, each rerun shorter.)
  Cost: 3 denied calls, time and tokens not split out, 2 sessions (agent-hiccups A1/A11)
  Rule: The secret guard matches only resolved path operands of read commands, never regex, sed-script or quoted pattern text; add the denied pipeline as an allow fixture in its test.
  Promoted 2026-12-18: `pattern_arg` in `secret-guard.py` (LESSONS-LOG).
- 2026-12-18 | hiccup | A1 SQL written from guessed column names
  What: Queries used column names that were guessed, not copied: one used `translation_group` right after a column list showing `group_uuid`; another joined on `event_uuid` (real: a differently named varchar column), then failed again on a varchar = uuid comparison.
  Cost: 3 failed queries, time and tokens not split out (A1 totals cover all tool errors of those sessions), 2 sessions (agent-hiccups A1)
  Rule: Before a join or filter on an unfamiliar table, read its column names and types from information_schema and copy them exactly, casting when a key's types differ.
  Promoted 2026-12-18: `token-cost` `gotchas.md` 6 (LESSONS-LOG).
- 2026-12-18 | tool-surprise | ship / kit-update steps, bind_pr on a kit repo PR
  What: Twice (2026-12-16) the PR was opened on the kit repo from a session whose working directory is the user's home, not that repo; `bind_pr` failed with "not a repository this session works in" and the session fell back to `gh pr checks` by hand after the failed call.
  Cost: 2 failed calls plus the fallback, 2 sessions (retro of 2026-12-16 transcripts)
  Rule: The ship and kit-update steps say: for a kit PR opened from a session whose cwd is not the kit repo, skip `bind_pr` and use `gh pr checks <n> --repo <owner/repo>` (add `--watch` to wait); never retry `bind_pr` there.
  Promoted 2026-12-18: `token-cost` `gotchas.md` 6, with the entry of 2026-12-15 (LESSONS-LOG).
- 2026-12-18 | hiccup | C11 config option handed to the owner unchecked
  What: A session handed the owner a sudo command setting a collector option from memory (`-S DISK,PSI`); the installed version rejects that keyword, the service failed to start, and the owner had to type a second sudo command to fix it.
  Cost: 1 extra owner sudo round, about 115k tokens on the retraction turn, 1 session (agent-hiccups C11, D8)
  Rule: Before handing the owner a command that sets a config option or flag, check it against the installed version (`<tool> --help`, its man page, or a dry run as the service user) and say which check passed.
  Promoted 2026-12-18: `token-cost` `gotchas.md` 7 (LESSONS-LOG).

<!-- from a 2026-12-18 retro, fixed in the kit PR that adds agent-call-cap -->
- 2026-12-18 | cost | subagent call cap, `maxTurns`
  What: two parallel `lean-worker` agents ran past the brief's "stop at 40 tool calls": 89 tool calls in 51 model turns, and 65 in 24. The agent file's `maxTurns: 60` never fired: it counts model turns, and the parallel tool calls of one reply are one turn (up to 10 in one reply). A retro read the first agent as 135 model calls and 12.1M tokens; those are transcript records, one per content block, each repeating its reply's usage.
  Cost: 4.4M and 1.2M tokens, counted once per model call (subagent transcripts, deduplicated by message id).
  Rule: a PreToolUse hook counts each subagent's tool calls by `agent_id` and refuses every call after the 40th with a reason to report done and left; it fails open; the count spans resumes. Count tokens once per message id, never per transcript record.
  Fixed: `call-cap.py` (`agent-call-cap`), `tests/call-cap-test.sh`, `token-cost` section 2, `lean-worker`, `02` decision 50.
- 2026-12-18 | cost | design gate, fresh session before the build
  What: a session approved a gated design at 141k context, then built and shipped the whole plan in the same session; the 150k reminder fires only on a new prompt, and the approval came in under it. `MAIN.md` 2 had no step at that point, and the token-cost "fresh session for a new feature" line was not acted on.
  Cost: 79 build and ship calls after the approval, 74 of them over 150k, 15.7M tokens, context up to 276k (main transcript, deduplicated by message id; the whole session: 125 calls, 24.3M).
  Rule: plan written and context over 100k: before the first task, offer a fresh session that reads only the plan path. 100k because a fresh session starts at about 75k to 90k, so above it every build call carries design talk the plan already holds.
  Fixed: `MAIN.md` 2 step 5, `token-cost` section 1.
