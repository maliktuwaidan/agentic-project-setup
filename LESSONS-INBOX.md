# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<server>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.
An entry marked `Kept` stays here until numbers show it is gone (a `cost` or `hiccup` entry is never dropped without them).

<!-- entries below -->

<!-- from server-28c40e, synced 2026-12-16 -->
- 2026-12-14 | cost | token-usage agents-over-40
  What: 124 of 431 agents ran over 40 calls (agent-token-usage).
  Cost: 81% of agent tokens; 233k per call after call 40 vs 107k before
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: tightened in PR #41 and #61; another server's last 2 days show 0 of 49 agents over 40 calls. Drop when the source server's next weekly report shows it gone.
  Kept 2026-12-22: report of 2026-12-21: 6 of 289 agents over 40 calls, 8% of agent tokens, 108k per call after call 40 vs 58k before.
- 2026-12-14 | cost | token-usage main-context
  What: main session context median 244k per call (agent-token-usage).
  Cost: 3300 of 3608 main calls read over 150k
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
  Kept 2026-12-16: tightened in PR #61 and the context-nudge hook (PR #72); another server's last 2 days: median 179k, 2264 of 3485 over 150k (65%). Not gone.
  Kept 2026-12-22: report of 2026-12-21: median 187k, 7183 of 10286 over 150k (70%). Not gone.
- 2026-12-14 | cost | token-usage one-tool-calls
  What: 72% of agent calls carried one tool call (agent-token-usage).
  Cost: each extra call re-reads the context
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days: 64%. Not gone.
  Kept 2026-12-22: report of 2026-12-21: 76%. Not gone.
- 2026-12-14 | cost | token-usage file-reads
  What: 700 whole-file reads over 5 KB and 81 repeat reads (agent-token-usage).
  Cost: each stays in the context and is re-read on every later call
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days: 31 whole-file reads over 5 KB, 2 repeat reads. Drop when the source server's next weekly report shows a like drop.
  Kept 2026-12-22: report of 2026-12-21: 133 whole-file reads over 5 KB, 12 repeat reads. Not gone.
- 2026-12-14 | cost | token-usage schema-loads
  What: 31 ToolSearch loads in one session (agent-token-usage).
  Cost: loaded schemas are re-read on every call
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days show no schema-load warning. Drop when the source server's next weekly report shows it gone.
  Kept 2026-12-22: report of 2026-12-21: 31 loads in one session. Not gone.

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-16 | hiccup | kit CI, openSUSE Leap 15.6 install job
  What: the Leap 15.6 job failed 3 of 5 runs in one day on mirror errors (zypper exit 106 "Failed to retrieve new repository metadata", then the 30-minute job timeout), which turned the `gate` check red on two PRs with no kit change at fault.
  Cost: 3 re-runs, 2 merges held about 1 to 2 h (session transcript).
  Rule: retry `zypper refresh` with a backoff in the Leap install step (or treat exit 106 as a mirror outage) so a distro mirror outage does not block kit merges.
  Kept 2026-12-16, owner decision: the logs show each failing repo hung 3 to 5 min on a curl timeout (Leap: 3 update repos, about 14 min, then the 30-min job limit; Tumbleweed: OSS repo skipped, exit 104), so a retry adds time and does not fix it. Options: prune the unused openSUSE repos in `tests/distro.sh`, or let the openSUSE jobs not fail `gate`. Every run since 07:19 UTC passed. (seen again 2026-12-16: the Leap job timed out on #80, a re-run passed)
  Promoted 2026-12-16 (owner chose pruning): `tests/distro.sh` keeps only repo-oss on openSUSE; every kit package installed from it alone (Leap 15.6: 87 in 27 s, Tumbleweed: 98 in 16 s) (LESSONS-LOG). A Tumbleweed repo-oss outage can still fail the job.

<!-- from server-b9f5f3, synced 2026-12-20 -->
- 2026-12-18 | gotcha | multi-app test runner + repo override env
  What: with a one-checkout override env set, the runner ignored it for a two-app gate but each app's mix wrapper still read it, so the second app's step ran the first app's suite (1405 false failures).
  Rule: to gate one app's worktree, run that app's lint and test wrappers directly, never the multi-app runner with the override set.
- 2026-12-18 | gotcha | mix format on .heex
  What: the formatter turned `<span class="sr-only"> {x}</span>` into `<span class="sr-only">{x}</span>`, so an accessible name lost its space and a test went red after a format-only commit.
  Rule: keep a needed leading space inside the expression (`{" " <> x}`), and run the tests after formatting, before the commit.
- 2026-12-18 | gotcha | worktree deps symlink + `git add -A` commit helper
  What: a `deps` symlink added to a worktree for asset builds showed as untracked because `/deps/` in .gitignore matches directories only, so a sweep-all commit would have committed it.
  Rule: remove such a symlink before every sweep-all commit and recreate it after, or ignore it via the worktree's own exclude.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): project fix (house setup repo PR 71). The worktree start command links the dependency folder itself and writes the path into the repo's `info/exclude`, so the link never shows as untracked.
- 2026-12-19 | hiccup | A11/E4 house edit guard, subagent briefs (seen again 2026-12-20: 4 more `sed -i` blocks, 3 of them in main sessions)
  What: file-editing subagents used `sed -i` and python file writes, which the house edit guard blocks; 7 blocks in 5 agents, 2 agents stopped on the first block.
  Cost: 876 s, about 18.7M tokens, 1 session (agent-hiccups)
  Rule: every brief for a file-editing agent says: edit with Edit or Write only; `sed -i`, python file writes and heredoc edits are blocked.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): the `lean-worker` agent file carries the rule, so no brief has to (kit PR 110).
- 2026-12-19 | hiccup | E4 auto-mode classifier "no verdict", parallel calls (seen again 2026-12-20: 7 more in 4 sessions) (seen again 2026-12-23)
  What: several Edit or Bash calls sent in one message all failed with "classifier gave no verdict: another call in this response was changed" when a hook rewrote one of them; 4 agents stopped there instead of resending.
  Cost: 894 s, about 20.2M tokens, 2 sessions (agent-hiccups)
  Rule: every brief says: on that error, resend each refused call alone, one per message, then go on; never stop the task on it.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): the `lean-worker` agent file carries the rule (kit PR 110).
- 2026-12-19 | cost | parent session relaying a child after handover (seen again 2026-12-20: 9 relay wakes in the session that released the charges work) (no drop 2026-12-20: a chain three sessions deep, 12 relay-only turns in the middle session, 21 note wakes, 33 calls and 5.9M tokens in the top one) (seen again 2026-12-23)
  What: after the build moved to a child session, the parent woke on each child note (about 25 times) only to relay it in a line, at 150k to 336k context.
  Cost: 179 main calls, 43.7M tokens, 1 session (agent-hiccups)
  Rule: once a task is handed to a child session, tell the owner to follow the child directly and clear or archive the parent; the child reports to the owner itself.
  Promoted 2026-12-20 (retro, owner: "Do all 10"): `token-cost/gotchas.md` section 6, desktop linked sessions (kit PR 106; LESSONS-LOG).
- 2026-12-19 | decision | plan-execution rulings that touch an owner decision
  What: an executing session ruled a new per-user spend share (a quarter of the monthly cap) under "rulings, not stalls", although the owner had chosen one shared cap; it reached the owner only in the final report, after the push.
  Rule: a ruling that changes a limit, permission or rule the owner chose is a question to the owner before the push, not a ledger ruling.
- 2026-12-19 | hiccup | B4 per-branch owner guard, no handover
  What: a branch guard that records one owning session per branch set blocked the session the work was handed to and its subagents (3 agents failed on it); with no handover command, that session edited the guard's state file itself after an owner "do all".
  Cost: about 1,350 s, about 19.6M tokens, 1 session (agent-hiccups)
  Rule: give the guard a handover command that records the owner's approval; a session never edits guard state by hand.
  Promoted 2026-12-20 (retro, owner: "Do all 10"): project fix, a handover command for the branch guard and no owner check in the change set's own worktree (house setup repo PR 64).
- 2026-12-19 | hiccup | D3 worktree gate and local browser pass
  What: a worktree with no deps and no built assets could not run about 30 snapshot tests or the asset build, and a browser pass against a dev server started from it failed on setup, not code; a control run on the deployed release was needed to tell.
  Cost: 1 extra browser run and a control run, 1 session (agent-hiccups)
  Rule: before a gate or browser pass in a worktree, link the main checkout's deps and build assets, and run browser checks against a deployed release, not a worktree dev server.
- 2026-12-19 | hiccup | guarded e2e creds and a script that sources them
  What: a hook blocks agents from reading the e2e admin creds file, but a helper script that sources it inside itself ran unseen; specs passed that way before the controller noticed the guard's intent was sidestepped. A later walk-through agent was blocked outright.
  Cost: 2 spec runs on a sidestepped guard, 1 blocked agent, 1 session
  Rule: when a guard blocks a secret file, do not run any script that reads it except the sanctioned wrapper; give agents a creds route (secrets-store entry or wrapper) before delegating a logged-in walk-through.
  Promoted 2026-12-20 (retro, owner: "Do all 10"): project fix, the e2e scripts take the creds from `agent-secrets run` env first (house setup repo PR 64); store entries handed to the owner.
- 2026-12-19 | hiccup | release blocked twice after a long-lived branch
  What: merge stopped on 'N behind master', the rebase pulled in master's changes to a shared test file that then crossed the file-size cap in CI only (local lint does not run validate:file-size).
  Cost: 2 extra CI runs and merge attempts, 1 session
  Rule: before merge, run the CI validate step for file size locally after any sync or rebase.
  Promoted 2026-12-20 (retro, owner: "Do all 10"): project fix, the branch tool runs the file-size check after sync and before merge, warnings only for changed files (house setup repo PR 64).
- 2026-12-20 | cost | a plugin's MCP server runs in every session with its tools denied
  What: the settings deny the graph plugin's MCP tools, but the plugin manifest still starts its server (uvx plus python) in each session; nothing can call it. Found while sizing sessions: one session held 14 processes and 840 MB, 630 MB of it MCP servers.
  Cost: about 150 MB of memory per open session, 0 calls in 14 days; with 5 sessions the server passed the 70% memory limit of the gate
  Rule: when the kit denies a plugin's MCP tools, also stop the server from starting (disable it in settings or drop it from the pinned plugin), and check per-session memory after adding any MCP server.
- 2026-12-20 | gotcha | probe output piped through `tail`
  What: a subagent's long-running probe was piped through `| tail`; it showed nothing until the command was killed, so the timing results arrived late.
  Rule: write probe output straight to a file (`> file 2>&1`) when the command may run past the tool timeout, then read the file.
- 2026-12-20 | hiccup | browser check behind an admin login, credentials not reachable
  What: a subagent asked to click through an admin page could not log in: the browser MCP has no secrets mapping, the test credentials file is read-denied, and no agent-secrets entry holds the admin pair; the check went to the owner as a hand-run script.
  Cost: 1 agent, about 80k tokens, 1 session
  Rule: before giving an agent a logged-in browser task, check that an agent-secrets entry or a browser-test scenario can supply the login; if neither exists, write the check as a script for the owner from the start.
  Promoted 2026-12-20 (retro, owner: "Do all 10"): same fix as the guarded e2e creds entry above.
- 2026-12-20 | hiccup | an edit agent stopped by the 40-call cap sends no report
  What: two `lean-worker` agents briefed "stop at 40 tool calls and report" ended at 42 and 41 calls with no hand-back; the cap refused the call that would have carried the report. The parent rebuilt the state from `git status`, file sizes and a test run. A read-only review agent told "stop at 35, your LAST action must be the report" reported at 27.
  Cost: 2 agents, about 6 extra parent calls at 170k context, 1 session
  Rule: brief an agent to report at 30 calls (10 under the cap), say the report is its last action, and size the task for 30; the parent checks a silent agent with `git status` plus the acceptance test, never a resume.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): `agent-call-cap` adds a warning line 10 calls before the cap (kit PR 110). The refused call was the hand-back call itself (`SubagentHandback`, 3 tries in each agent); its exemption landed earlier the same day (kit commit ecea6b3), after those two agents ran.
- 2026-12-20 | gotcha | baselined big files leave no room for a feature
  What: the file-size gate refuses any growth of a baselined file; three files a feature had to touch had 87 to 880 bytes of headroom. Found only when writing the agent brief, after the plan was approved.
  Rule: in recon for a plan, run the size check on every file the plan names and write the headroom into the plan; a file with none gets "move X out first" as its own step.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): project fix, the size script has a `--headroom` mode with a test (app repo, plan branch pushed and held for the next code release), and the house plan rule lists headroom per file (house setup repo PR 68). Seen again the same day: the script itself had 3 bytes of room, and a kit PR went red once on two files 100 and 330 bytes over.
- 2026-12-20 | gotcha | a Bash call that starts with `wc` is rewritten by the output hook
  What: a subagent's read-only batch starting with `wc` was rewritten by the output-condensing hook, and auto mode then asked for the call again (subagent report).
  Rule: start a read-only batch with `grep` or `sed`, or budget one extra call.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): folded into `token-cost/gotchas.md` section 6, auto mode and a hook that rewrites the command (kit PR 110).
- 2026-12-20 | gotcha | the outside-the-repo format check reads the shared checkout, not a linked worktree
  What: run from a linked worktree, the format-copies script formatted the shared checkout's files (another branch) and said "already formatted"; the app's lint gate then found real drift in the worktree file.
  Rule: in a linked worktree, check format with the mix wrapper pointed at the worktree (`format --check-formatted`), or the lint gate; never trust the copy script there.
- 2026-12-20 | gotcha | a fresh linked worktree has no built static assets
  What: 73 tests that intern built CSS failed with enoent in a new worktree (built assets are gitignored); the code was fine. A symlink does not satisfy a `/dir/` ignore rule, so it shows as untracked.
  Rule: before a full suite in a new worktree, copy the shared checkout's built asset dir in (a real dir, ignored), or read a failure list by cause before debugging.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): project fix (house setup repo PR 71). The worktree start command copies the shared checkout's built assets in as a real directory and links the dependency folder, both from two optional profile keys; `git status` in the new worktree stays empty.
- 2026-12-20 | gotcha | tests on a shared live DB that expect an absolute row count
  What: a test asserting a table count of 0 broke once real usage rows existed in the dev DB the sandboxed tests share.
  Rule: in a suite that runs on a live DB, assert a count delta (before/after), never an absolute count.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): project fix, a deterministic check in the release preflight (house setup repo PR 68). Measured first: 0 absolute counts and 12 name-only lookups in 4 of 234 test files; the 12 are its baseline.
- 2026-12-20 | gotcha | the merge gate's preflight tests the shared checkout, not the change set's worktree
  What: a worktree change set (CI green, own suite green) was refused at merge because the gate's preflight ran the test suite on the shared checkout, which another session had on its own branch with one red test (2767 tests run vs the change set's 2727). It can equally pass on the wrong tree.
  Rule: before merging a worktree change set, check which branch the shared checkout is on and whether its tests are green; the merge gate's preflight should read the manifest's worktree path.
- 2026-12-20 | gotcha | a terse-output env var left in the shell hides PASS lines from a script under test
  What: a test that greps a script's PASS lines saw none because the shell still had the terse-output switch set (subagent report).
  Rule: test scripts unset the terse-output switch before running the script under test.
- 2026-12-20 | gotcha | the vendored engine copy inside a config-repo worktree has no bin links
  What: in a worktree of the config repo, the vendored engine has no `bin/` links, so the pre-commit hook and engine calls failed (subagent report).
  Rule: keep the engine env var pointed at the main checkout's vendored engine while working in a worktree.
- 2026-12-20 | gotcha | hand-made check data in a shared dev database broke the release gate
  What: tests ran on the live dev tables in a sandbox; a test looked a new row up by name alone, and a check row with the same name, added by hand after the last green gate, gave it two rows. The release preflight refused the merge: 1 extra commit, 1 CI run, 2 full suite runs.
  Rule: a test on shared live tables looks rows up by its own parent key, never by a name alone; after adding check data to a shared database, run the touched test files once before the release gate.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): same check as the absolute row count entry above (house setup repo PR 68).
- 2026-12-20 | cost | a release command that needs a terminal ran its whole gate, then refused
  What: the merge command ran every gate (about 5 min) and only then stopped for "no controlling terminal"; the documented agent flag was in the release doc.
  Rule: before the first release command of a session, read its usage for the no-terminal flag and pass it on the first run.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): project fix, the merge command refuses a missing terminal right after its arguments, before any gate, and names the flag (house setup repo PR 68; proven by a real call: exit 1 after 0 s).
- 2026-12-20 | gotcha | a dev deploy builds the shared tree, and another session switched its branch mid-build
  What: a deploy started on clean master; 6 minutes in, another session checked out its own branch in the same tree. The build picked up that branch's files and the stamp named that branch; that session then redeployed its own build a minute later.
  Rule: deploy from the shared tree only after saying which session holds it, and compare the deploy stamp's branch and commit with what you meant to ship before reporting the deploy.
- 2026-12-20 | hiccup | B3 startup context over 60k in every session
  What: sessions start at 75k to 82k tokens before the first reply (always-loaded rules, the skill listing with superseded and duplicate entries, MCP server instructions); the trigger fired in 164 scanned sessions.
  Cost: about 77k tokens re-read on every call; a 200-call session reads about 15M for it, 16 sessions audited (agent-hiccups)
  Rule: measure the startup load by part once, remove superseded skills and unused plugin listings, and keep it under 60k.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): measured by part and handed to the owner as a ranked list with the exact line or command per row (a report file in the home folder). Median 77.3k of 10 sessions; 52k of it is the system prompt and tool schemas, the skill listing is 8.1k. Every removal that counts is owner-only (app settings, account skills, plugin switches), so nothing was applied; all rows together give about 63.5k, under 60k only by starting sessions outside the desktop app.
- 2026-12-20 | hiccup | B1 sessions run to 240k to 430k context before a compaction (seen again 2026-12-20: a side session took 8 unrelated owner requests from 77k to 355k, a release included, 37.0M tokens; a fork of a long session started a new task at 213k, 45 calls, 10.6M)
  What: 9 audited sessions kept taking requests past 220k; compactions came at 243k to 433k. One session read 46.7M tokens in 227 main calls, 185 of them over 150k, after a release, two follow-up releases and a retro in the same session.
  Cost: compaction groups alone 31.3M and 9.0M tokens in two sessions; 9 sessions (agent-hiccups, agent-token-usage)
  Rule: at a task boundary over 200k, start the next request in a fresh session that reads the state file; a release or a retro asked after a build is a boundary.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): `agent-context-nudge` reminds from 200k (was 300k); `MAIN.md` section 7 and `token-cost` section 1 name a release and a `/retro` as task boundaries (kit PR 110). Measured: at 200k the line reaches 120 of 245 typed prompts in 7 days, at 300k it reached 38.
- 2026-12-20 | hiccup | A11 secret guard blocks a read of a scratch file and does not name what matched
  What: `sed -n`/`grep` on a scratch log, and a grep started from the home folder, were refused as reaching a protected secret path that the command did not name; the retry was a guess. One refused chain held a format, suite and push that had to run again.
  Cost: 559 s, about 5.1M tokens, 2 sessions (agent-hiccups)
  Rule: the guard prints the argument that matched; until then, grep named files only, never from a folder root.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): the deny message names the command word, the argument as written and the resolved path (kit PR 110; 1,500 replayed commands, 0 decision changes). Cause of the scratch file refusal, not fixed: a `sed` script holding `(.*)` is cut into the piece `.*`, which globs to a protected dot folder when the working folder is the home folder.
- 2026-12-20 | hiccup | A8 a foreground command ran into the 600 s ceiling
  What: a `find` from the home root at depth 4 and a CI status call without its watch flag each ran 601 s in the foreground and ended on the timeout, not on a result.
  Cost: 1,202 s, 2 sessions (agent-hiccups)
  Rule: scope `find` to one repo folder; read CI state with the watch flag in the background.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): corrected, then a `gotchas.md` line and a detector fix instead of a guard (kit PR 110). The four 600 s calls never started: each result is "CPU gate: waited 600 s in the queue" (2% to 11% CPU, 71% to 78% memory), and decision 54 has since stopped low memory from holding shell commands. The proposed `find` guard matched 2 of 151 foreground `find` calls in 7 days, both under 10 s, none of the four; `agent-hiccups` A8 now skips a queue hold.
- 2026-12-20 | hiccup | A1 artifact publish refused: the latest version was not viewed
  What: a publish call made without reading the artifact first was refused; two parallel subagents hit the same refusal on their first publish.
  Cost: 3,260 s, about 19.5M tokens, 1 session (agent-hiccups)
  Rule: read the artifact in the same turn before a publish, and say so in every brief for an agent that publishes.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): `token-cost/gotchas.md` section 6, artifact publish or republish, with a trigger in `SKILL.md` section 6 (kit PR 110).
- 2026-12-20 | decision | a relayed owner approval was refused by the child that held the branch
  What: one rule says the session that holds a branch releases it and the parent only relays the owner's word; another says an approval relayed by a peer is not the owner's word. The child asked the owner again; the parent then ran both releases itself and told the child to stand down.
  Cost: 1 relay round, 5 parent wakes at about 250k context, the owner asked twice, 3 sessions
  Rule: the session where the owner typed the approval runs the release and tells the holder to stand down first; no approval is relayed.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): `token-cost/gotchas.md` section 6, linked sessions: an owner approval is never relayed (kit PR 110); the same line is in the house memory note on relayed decisions.
- 2026-12-20 | cost | a release gate failed on tests without naming the test
  What: the merge gate printed "mix test failed:" with nothing under it, so a second full suite run was needed to find the one failing test.
  Cost: 1 extra suite run (about 2 min) and 1 parent wake, 1 session
  Rule: a gate that runs a suite prints the failing test names, or the path of the log that holds them.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): project fix (house setup repo PR 68). The preflight already printed the names and the log path; the merge gate kept only lines starting with FAIL and dropped them. Now at most 20 names and the log path reach the merge output.
- 2026-12-20 | gotcha | a background chain that ends in `echo rc=$?` reports exit 0
  What: three background jobs written as `cmd > log; echo "rc=$?" >> log` were reported as "exit code 0" although the command had failed; the failure was found only by reading the log.
  Rule: let a background command end on its own exit code; write the marker with `|| echo FAILED`.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): `token-cost/gotchas.md` section 6, background chain (kit PR 110).
- 2026-12-20 | detector-gap | agent-hiccups
  What: the `main:N` evidence numbers from `show` are off by one or more against the raw transcript lines, so a single-line read returns a neighbouring record (3 audit agents reported it).
  Rule: `show` prints the record type and tool name beside each evidence line, or the exact raw line number.
  Promoted 2026-12-20 (retro, owner: "do all recommended"): evidence whose text is a tool result now carries the result record's line, not the call's (kit PR 110); stored details keep the old numbers until the next scan.
- 2026-12-20 | gotcha | dev deploy script and linked worktrees (seen again 2026-12-20: the same branch build was replaced 3 times by 3 other sessions; 9 shots retaken, 2 extra deploys, and finding who had deployed took 4 relay rounds because the stamp does not say)
  What: the dev deploy builds the shared checkout only, so a branch that lives in a linked worktree reaches the dev site only by switching the shared checkout to it, and the next deploy from any other branch silently replaces it (a feature "vanished" from the dev site).
  Rule: before deploying to the dev site, read the deploy stamp and say whose branch build it replaces; a worktree branch needs the owner's word for the shared checkout switch, then switch back in the same job.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): project fix (house setup repo PR 71). The deploy stamp records who deployed and the build it replaced, with one line per deploy in a log; the deploy refuses to replace another deployer's branch build younger than 120 minutes unless `--replace` is passed, and names whose build it is. Measured on 7 days: 36 dev deploys, 120 minutes blocks 5, all another session's build (60 minutes misses a 110 minute overwrite). The screenshot tool prints the dev build on its page line.
- 2026-12-20 | gotcha | kit test scripts need the kit folder as their argument
  What: `tests/context-nudge-test.sh` and `tests/core-rules-test.sh` run bare fail with "can't open file '/context-nudge.py'" or "$1: unbound variable"; three subagents lost a call each on it.
  Rule: run a kit test as `bash tests/<name>-test.sh "$PWD"`; a test that needs an argument prints its usage when the argument is missing.
- 2026-12-20 | gotcha | a commit-message hook refuses a double-quoted `-m`
  What: four subagents were given `git commit -m "..."` in their brief; a house commit hook refused the double-quoted form and each spent a call on the retry, one of them its 40th.
  Rule: a brief gives the commit as single-quoted `-m` or `-F <file>`.
- 2026-12-20 | gotcha | a caller that filters a tool's output
  What: a preflight printed the failing test names; its caller kept only lines starting with FAIL, so the names never reached the operator, and the preflight's own tests were green.
  Rule: when a caller filters a tool's output, test the caller's output, not only the tool's.
- 2026-12-20 | detector-gap | agent-token-audit
  What: its "descriptions" budget line showed 3,481 tok while the real skill listing of a session was about 8,100 tok: built-in, desktop app and account skills are not counted.
  Rule: measure the listing from the `skill_listing` record of a transcript, or add those sources to the audit.
- 2026-12-20 | cost | linked worktrees of a repo with skills, under the session's folder
  What: each worktree of a repo that carries a `.claude/skills/` folder added its skills again under a scoped name (6 entries, about 1,600 tok) the moment the session touched a file in it; three worktrees and the main checkout added 19 entries in one session.
  Cost: about 5,000 tok re-read on every later call of that session, 1 session
  Rule: keep such worktrees few, and remove each as soon as its PR is merged.
- 2026-12-20 | gotcha | the kit's MCP share step and a config file that is a link into a tracked repo
  What: the update rewrote the project MCP file; here that file is a link into a tracked config repo, so the repo stayed dirty with a change nobody committed, and that repo's direct-commit path refused the next rule edit (it went through a PR instead).
  Rule: after a kit update, run `git status` in the repo a linked config file points into, and commit or hand over what the update changed.
- 2026-12-20 | cost | goal wake-ups while only the owner's answer is left (no drop 2026-12-20: the `token-cost` goal rule was followed, each wake answered in one line)
  What: a session-scoped goal whose text held a judgment only the owner can give ("intuitive") kept waking the session after the work was done; each wake re-read the whole context to write one line. The owner was away for 13.5 hours.
  Cost: 171 wakes, 163 main calls at 221k context each, 36.1M of the session's 55.4M tokens, 1 session (transcript count)
  Rule: at the first turn of a goal, name each item only the owner can judge and ask the owner to restate it as a provable one; when only an owner answer is left, hold the turn open on one owner question instead of ending it (test first that a pending question stops the wake-ups).
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): `token-cost/gotchas.md` section 6, `/goal`, rewritten to this rule, and `context-nudge` adds one goal line to a `/goal` prompt (`AGENT_GOAL_NUDGE`, 0 = off; kit PR 113). Measured: 3 `/goal` prompts in 3 sessions in 7 days; the hook receives the raw line. The hold on a question rests on the log of 1 session (3 questions open 25, 3 and 6 minutes, 0 wake-ups): a headless probe cannot be built, `claude -p` offers no question tool.
- 2026-12-20 | hiccup | C10 push in the same command chain as a full test run
  What: one command ran format, the full suite, commit and push joined so that the push did not depend on the suite; the suite had 1 failure and the push went out before the output was read. CI went red on the branch.
  Cost: about 6 calls to diagnose, 1 red CI run, 2 follow-up sessions, 1 session (audit agent)
  Rule: a push or commit follows a test run only behind `&&` and a passed-tests count read from the output; the edit guard refuses a chain that joins a suite and a push with `;`.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): project fix (house setup repo PR 71). A Bash guard rule refuses one command that runs a suite and later pushes with anything but `&&` between them (a pipe needs `set -o pipefail`; a push inside a `then` branch passes). Replay of 9,675 commands from 7 days: 4 denied, all four pushed whatever the suite said.
- 2026-12-20 | hiccup | C10 UI "screenshots done" from a static render and a sample without the real page shell
  What: a UI rebuild was reported done from pages rendered outside the deployed app; the approved HTML sample had been drawn at full width without the app's fixed sidebar. On the real page a panel was off screen at the common laptop width and one block rendered 3 times.
  Cost: 1 fix round (1 commit, 10 extra shots), 2 extra dev deploys, about 10 calls for the render harness, 2 sessions (audit agent)
  Rule: draw a UI sample inside the real shell at the widths of the acceptance check, and call a UI step done only from shots of the deployed build, with the deploy stamp read before and after the shot run.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): the rule is a line in the house memory note on UI design; the screenshot tool prints the dev build on its page line, so a build change shows in a shot run (house setup repo PR 71).
- 2026-12-20 | hiccup | E2 two unlinked sessions fixed the same red test on the default branch
  What: a session was started to fix one failing test; another session, not linked to it, fixed and released the same test meanwhile. The first session's branch rebased to nothing.
  Cost: 62 calls, 65 min, 7.7M tokens, 1 session (agent-hiccups)
  Rule: before fixing a red test on the default branch, list the open branches and recent default-branch commits that touch the test file; one command for it beats a rule.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): project fix (house setup repo PR 71). The branch start command prints the open plan branches (name, age, last subject) and, with `--files <paths>`, the open branches and the last 10 default-branch commits that touch those paths. Printing only.
- 2026-12-20 | detector-gap | agent-hiccups
  What: three hiccups got no ID: a push sent in the same chain as a suite run whose output shows failures; a deploy stamp that changed between two screenshot calls of one session; turns that only relay another session's note. Session notes and peer messages are flagged as D2 owner corrections (3 false hits in 2 sessions).
  Rule: new triggers: push after a failing suite in one command, threshold 1, home GP; relay-only turns, threshold 5, home G; D2 skips records that are session notes, peer messages or hook output.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"), D2 part only: D2 reads only what the owner typed, with session notes, cross-session messages and hook output cut out first (kit PR 113; sessions with a D2 hit on one day: 6 before, 5 after). The three new triggers stay open until seen a second time.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"), relay-only part: seen in a second and third session, now trigger E5 (kit PR 116). The other two triggers stay open.

<!-- from server-b9f5f3, synced 2026-12-20 -->
- 2026-12-20 | cost | resuming a subagent that stopped at the call cap
  What: an edit agent stopped at the 40-call cap (under 80k context) was resumed with its own done-and-left list; the cap hook kept its count and refused the first new call, so the resume returned only a second report.
  Cost: 1 wasted resume, 2 parent wakes at about 270k context, about 9 min, 1 session
  Rule: after a cap stop, start a fresh agent from the report; resume only an agent that stopped under the cap.
- 2026-12-20 | hiccup | B1 new work arrives as the answer to a question, past the 200k reminder (no drop 2026-12-20 for "sessions run to 240k to 430k context before a compaction")
  What: a session at 296k closed a retro with two owner questions; the answers started a second build round and a release in the same session, which ended at 377k. The 200k reminder is added to typed prompts only: it reached neither the answers nor one prompt typed while a turn was running, and fired first on the next slash command at 371k, where the session did offer a fresh one.
  Cost: 52 main calls at 296k to 377k, 17.9M tokens, 78 min, 1 session (transcript count by message id)
  Rule: over 200k, a question whose answer can start build or release work offers "in a fresh session" as its first option; the reminder hook also adds its line to the answer of a question and to a queued prompt.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): `agent-context-nudge` adds its line to the owner's answer to a question (PostToolUse on the question tool) and `token-cost` section 1 has the fresh-session-first row (kit PR 116). Measured on 7 days first: 13 of 36 answers arrived over 200k; a queued prompt already got the line (2 of 2). The prompt without a line was a typed one behind an app status note: 0 of 15 such prompts got it, 4 of 4 plain ones did; the hook now cuts the note first.
- 2026-12-20 | cost | goal wake-ups while only the owner's answer is left (seen again 2026-12-20: with the hold on a question in use, 5 questions stayed open 25, 3, 6, 2 and 2 minutes with 0 wake-ups; 4 goal wakes in 78 minutes against 171 before)
  What: the goal's judge refused an owner answer whose option label joined the verdict with a second decision ("yes" plus a release go-ahead); a second question that carried the verdict alone closed the goal.
  Cost: 4 goal wakes and 1 repeated owner question, 6 main calls at 298k to 372k, about 2.1M tokens, 1 session (transcript count)
  Rule: the question that closes a goal has one option whose label repeats the goal's own judgment words and holds no second decision.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): `token-cost/gotchas.md` section 6, `/goal` (kit PR 116).
- 2026-12-20 | cost | turn-end notes of a started session wake a large parent (seen again 2026-12-20: the detach rule for linked sessions exists and was applied only after the 4th note)
  What: a parent at 342k started a long-running session whose result it did not need; each time that session ended a turn to wait for its own agents, a note woke the parent for one line. Detaching it to top level stopped the notes. An earlier parent in the same family wrote 9 relay-only turns at 175k to 190k.
  Cost: 12 relay-only turns and 1 detach turn, about 3.8M tokens, 22 min until the detach, 2 sessions (transcript count)
  Rule: a parent that needs no result back detaches a session in the same turn that starts it; the brief of such a session says it reports to the owner.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): `token-cost/gotchas.md` section 6, Desktop linked sessions, and the new `agent-hiccups` trigger E5 for relay-only turns (kit PR 116).
- 2026-12-20 | gotcha | a session start is refused in a turn a hook began, even after the owner's answer to a question
  What: the owner chose "apply all in a fresh session" in a question dialog; the turn had been started by a stop-hook message, so the app refused the start ("only on the user's own words"). The session went out as a card and started only when the owner typed the same answer again.
  Cost: 2 extra calls at 297k context, 12 min until the work started, 1 owner answer given twice, 1 session
  Rule: in a turn begun by a hook, a notification or another session, propose the session card first and let the question say "click the card to start"; never plan on starting it from the answer.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): `token-cost/gotchas.md` section 6, Desktop tools (kit PR 116).
- 2026-12-20 | cost | one edit agent for 8 files reached the call cap before its first green run (no drop 2026-12-20 for the warning 10 calls before the cap: it fired at call 30 in both agents, one still ended with nothing committed)
  What: a parent sent one edit agent a change over 2 code files, 5 test files and 1 doc. The agent wrote the tests first, was warned at call 30 before any code edit, ran the tests against the new code first at call 40 and stopped with the output unread. The run held a compile error (a deleted helper still had a caller), found by the next agent.
  Cost: 2 agents (42 and 36 tool calls), 3.1M agent tokens, 16 min, 1 refused resume, 1 session (transcript count)
  Rule: split by files before dispatch as the size rule says (over about 4 files: two agents), and an edit brief says "compile after the last code edit, before the test files".
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): `token-cost` section 2 brief line and the `lean-worker` agent (kit PR 116); the split by files was already the size rule.
- 2026-12-20 | hiccup | a deploy skill's "run in the background, wait for the notification" line, followed by a subagent (seen again 2026-12-20 for "dev deploy script and linked worktrees": the agent again switched the shared checkout to build a branch that lives in a linked worktree, while other sessions were open on the box)
  What: a deploy subagent followed the house deploy skill, started the deploy in the background and ended its turn on "waiting for the notification"; that interim notice woke its parent at 354k for one line. The deploy command still has no way to build a named worktree.
  Cost: 1 text-only parent call at 354k, 0.35M tokens per deploy by a subagent, 1 session (transcript count)
  Rule: a deploy skill says who waits how (main session: background and notice; subagent: one wait call per 170 s on an end marker), and the dev deploy command takes the worktree to build, so the shared checkout is never switched.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): project fix (house setup repo PR 73). The dev deploy command takes `--worktree <dir>` and gates, builds and stamps that tree; the house deploy skill says who waits how (main session: background and notice; subagent: one wait call per 170 s on an end marker, one report).
- 2026-12-20 | gotcha | xtrace on a job that runs a script which sources an app env file
  What: a deploy subagent put `set -x` in front of a job that ran the deploy script; the house Bash guard refused it (xtrace would print every secret the script loads). The same job without it passed.
  Cost: 1 refused call, 1 session (subagent lesson candidate)
  Rule: never put xtrace around a script that sources an env file; tee its own output to a log.
  Dropped 2026-12-20 (retro, owner: "Apply all (Recommended)"): one-off, 1 refused call in 1 session; the guard that refused it already names the reason.
- 2026-12-20 | detector-gap | agent-hiccups
  What: relay-only turns seen in a second and third session (9 turns at 175k to 190k; 3 turns at 342k to 352k): still no ID. A8 slow command fired 6 times in one session and all were intended: a prescribed 170 s wait call, 3 test runs of 126 to 151 s, a screenshot run, and a session-offer card that waited 377 s for the owner (that one is an owner wait, D8).
  Rule: new trigger: relay-only turns (a turn whose only input is a session note or a cross-session message and whose output is text), threshold 5, or 3 when context is over 200k, home G. A8 skips a `timeout 170 sh -c 'until ...'` wait and calls to the session-start and question tools.
  Promoted 2026-12-20 (retro, owner: "Apply all (Recommended)"): trigger E5, relay-only turns, 5 in a session or 3 over 200k (fires in 12 of 199 sessions of 7 days; 11 more have 1 to 4 and stay quiet), and A8 skips the prescribed wait call and the session-start tool; the question tool was skipped already (kit PR 116).
- 2026-12-20 | gotcha | a headless probe that needs its own hook settings
  What: a probe agent's redirect to a relative `.claude/settings.json` was refused by a deny rule even after `cd` into a scratch folder, and `jq --arg` inside a shell `for` loop printed jq's usage text.
  Cost: 2 refused or failed calls, 1 session (subagent lesson candidate)
  Rule: write a probe's hook settings with the Write tool and an absolute path, and put a multi-file jq selection in a script file.
- 2026-12-20 | gotcha | a guard's 10 s hook timeout and long commands
  What: a review timed a PreToolUse Bash guard at 5.7 s for a 7.2 KB multi-segment command and 12 s for 14.4 KB, before any new rule; a hook that passes its timeout lets the command through, so every rule goes silent on long commands. One new rule added 2 to 3 forks per segment until it was limited to segments that hold its words.
  Cost: 1 review finding, 1 fix round, 1 session (reviewer agent, timed runs)
  Rule: time a guard on a 200-segment command before shipping a rule, and call a helper that forks only for segments that hold the rule's words.

<!-- from server-b9f5f3, synced 2026-12-20 -->
- 2026-12-20 | cost | shell, a Phoenix app's digested static assets folder
  What: `ls -la priv/static/assets/*.css` to check one built file listed about 100 digested copies.
  Cost: 1 call, about 6k tokens of file names that stayed in context for the rest of the session.
  Rule: test the one file by name (`ls priv/static/assets/app.css`), never a glob in a folder that keeps digested builds.
- 2026-12-20 | gotcha | a wait recipe in a skill that names its log through a shell variable
  What: a skill line told a subagent to wait with `timeout 170 sh -c 'until [ -e "$L.done" ]; do sleep 10; done'`; inside single quotes the inner `sh` has no `$L`, and a variable set in one Bash call is gone in the next, so every wait would have run to its timeout. A reviewer caught it by running the line with the marker present (exit 124).
  Cost: 1 review finding, 1 fix round, 1 session
  Rule: a wait or log recipe in a skill writes one literal absolute path in every call, never a shell variable.
- 2026-12-20 | cost | an edit brief for scripts under a size gate, with no headroom figures
  What: a parent briefed an edit agent to add about 1.5 KB to two scripts that a commit gate holds at a byte ceiling (4 and 265 bytes of headroom). The agent's work passed its tests; the commit was refused, and the parent moved the new code into part files and ran the real build proof a second time.
  Cost: 1 refused commit, about 14 main calls at over 250k context, 1 repeated 10 minute build, 1 session
  Rule: before a brief, read the size headroom of every file it names; a file with less room than the change gets "new code goes in a part file" in the brief.
- 2026-12-20 | gotcha | agent-clean and sessions the Desktop app still holds open
  What: the retro clean up could delete no finished session of a family. While the app held their processes, `agent-clean` kept all 7 as "still open"; after the owner approved the app's own delete card (5 of 6 deleted, 1 refused for a live Remote Control client), the transcripts stayed on disk on the remote host and `agent-clean` kept them as "no match in a session list", because another session had registered a newer list. 65 MB in 6 transcripts are left with no session in the app.
  Cost: 2 clean-up passes, 1 background wait of 10 min, about 8 main calls, 1 owner card, 1 session
  Rule: `agent-clean sessions` takes the ids the app's delete result names (`--app-deleted`), or treats a session present in the previous list and absent from the new one as deleted in the app; `cleanup.md` says which comes first for a session the app holds open.
- 2026-12-20 | cost | E5 session-start tool: nothing fires in the turn that starts a session (seen again 2026-12-20 for "turn-end notes of a started session wake a large parent": third session family of the day)
  What: in one family of 7 sessions on 3 levels, 5 sessions were started and 0 detached. 31 of 56 child turn ends were interim ("waiting on" own background agents, as the reply rule prescribes), and each one woke the session above. A note from the third level cost two wakes: its starter at 281k to 442k, then the top session at 190k to 224k. The top session had read the linked-sessions row minutes before its first start; the 200k reminder was followed by starting a nested session, which kept the large session in the loop for 11 more wakes.
  Cost: top session after its first audit: 18 note wakes, 29 calls at 171k to 224k, about 5.7M tokens (14 text-only wakes 2.8M); two middle sessions: 5 wakes, 6 calls, about 2.0M; 3 sessions (transcript count by message id; `agent-hiccups` E5 x20, 25.9M for the whole top session)
  Rule: `agent-context-nudge` runs as PostToolUse on the session-start tool and adds one line: detach the new session in this turn unless a named later step here needs its result; the 200k reminder text says a session started for the next request is detached and reports to the owner.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): `agent-context-nudge` runs as PostToolUse on the session-start tool and adds the detach line when the result holds a started session id; the 200k text says a session started for the next request is detached and reports to the owner; the `token-cost` rows point at the hook (kit PR 118).
- 2026-12-20 | cost | reading what the owner typed in a session another session started
  What: a parent had to confirm that a child's production release was approved by the owner in the child. The session events tool returned fragments and no typed prompt in 4 calls; the parent fell back to git checks and could not confirm the words. Later the parent's hand-over described two children as waiting on the owner although both had been answered 20 and 66 minutes earlier. One `jq` line over the transcripts (`origin.kind == "human"`, text after the last status note) printed every typed prompt of 5 sessions with its time.
  Cost: 10 parent calls at 188k to 196k, about 1.9M tokens, 3 wrong states in one hand-over, 2 sessions (transcript count)
  Rule: `agent-hiccups said <title words or id>` prints the owner-typed prompts, question answers and permission grants of a session with their times; a parent confirms an approval or a waiting state with that one call, never with the events tool.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): `agent-hiccups said <title words or id>` and a `token-cost/gotchas.md` row for linked sessions (kit PR 120). A grant saved as a permanent rule and a prompt the app sent for the owner are not printed.
- 2026-12-20 | cost | applying a retro's approved rows in one session (seen again 2026-12-20 for "B1 sessions run to 240k to 430k context before a compaction")
  What: one fresh session applied 13 rows in 3 repos: 9 row agents handed their reports back into the main context (81k to 294k), the main session landed 5 PRs at 294k to 416k and then took a production release at 424k. No compaction, no fresh-session offer; the typed release prompt carried no reminder line (it stood behind an app status note; fixed later the same day).
  Cost: 138 main calls, 122 over 150k, median 301k, peak 451k, 40.5M main tokens of 52.5M, 75 min, 1 session (`agent-token-usage --session`)
  Rule: lesson skill part 4, apply step: more than 5 rows or more than one repo gets one detached apply session per repo, and each row agent lands its own PR and reports one line.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): lesson skill part 4, apply step (kit PR 117).
- 2026-12-20 | hiccup | A11 secret guard: a regex inside a quoted program is still read as a glob (seen again 2026-12-20, after the fix for a word that holds a parenthesis)
  What: with the paren fix installed, a `jq` program that held `gsub("<tag>.*?</tag>";"")` was refused: the piece `.*?` was resolved as a glob to a protected folder. The message says not to work around it, so the count or filter is dropped or rewritten without a regex. Earlier the same day the same false match on a `sed` script dropped a test count and started a side session for the fix.
  Cost: 3 refused calls in 3 sessions, 1 dropped check, 1 side session of 32 min and 6.2M tokens (`agent-hiccups`, `agent-token-usage --session`)
  Rule: the guard reads a glob only in a word the shell would expand: a piece inside single or double quotes that is an argument of `jq`, `sed -E`, `grep -E` or `awk` is a program, never a path.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): in part. A regex piece of a `sed`, `awk` or `grep -e` program word is no glob (kit PR 119; security review in two passes, the first found 3 deny to allow and they were fixed; replay of 9,824 commands: 1 deny to allow, a false denial, 0 allow to deny). The reported `jq` command has another cause and is the next entry.
- 2026-12-20 | hiccup | A11 secret guard: a substitution inside a double-quoted string flips the quote pairing
  What: the reported `jq` denial did not come from the program rule. The command echoed a double-quoted string that held a substitution whose inner command had single quotes around a double quote; the tokenizer replaced the substitution without closing the string, the pairing flipped for the rest of the line, and the `jq` program after it was cut into pieces. A build agent briefed from the retro's description could not reproduce it in a fake home; the replay of real commands found the shape. A first fix was held back: with it two crafted commands went from deny to allow.
  Cost: 1 of 31 denials in 7 days of commands (replay), 1 extra build round of 26 calls, 1 fix parked on a local branch
  Rule: a guard fix starts from the real refused command, replayed through the guard, before the build brief is written; the pairing fix gets its own PR with its own review and replay.
- 2026-12-20 | gotcha | a commit-message hook refuses a double-quoted `-m` (seen again 2026-12-20: 7 edit agents in one session)
  What: 7 `lean-worker` agents of one session each lost a call to the refusal; one retry was the agent's 41st call, so it handed back "nothing is committed" and the main session committed for it at about 300k context.
  Cost: 7 refused calls, 1 capped agent, about 3 main calls at 300k, 1 session (`agent-hiccups`)
  Rule: `lean-worker` says it once: write the commit message to a file with Write and commit with `-F <file>`.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): one line in the `lean-worker` agent (kit PR 117).
- 2026-12-20 | gotcha | `gh pr merge --match-head-commit` with a short sha
  What: a background land chain passed its check watch, then the merge failed on "Could not coerce value to GitObjectID" because the head was given as 8 characters; the retry listed the checks and chained the merge with `;`.
  Cost: 1 extra wake, 1 extra call at 184k, 25 s, 1 session (`agent-hiccups`)
  Rule: `--match-head-commit` takes the full sha from `git rev-parse`, and the merge stays behind `&&` after the check watch.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): `token-cost/gotchas.md` section 6 (kit PR 117).
- 2026-12-20 | detector-gap | agent-hiccups
  What: A8 counted waits that are no slow command: 312 s for an auto mode verdict on a call that never ran, and 3 holds in the CPU queue. A6 counted the same two classifier denials a second time. Not caught at all: a forge command that prints "this repo is not set up" with exit 0 and is sent twice; a production release command sent by a main session over 200k context (seen at 233k and 424k).
  Rule: A8 takes the time from the command's own start, skipping queue and verdict waits; A6 merges with the A1 of the same call; new trigger: release or land command in a main call over 200k, threshold 1, home G.
  Promoted 2026-12-20 (retro, owner: "All, fresh sessions"): A8 times a command from its own start record (48% of recent calls carry one) and skips a verdict or queue wait without it; A6 drops the denial event that A1 already counted; new trigger B5, release sent over 200k context, threshold 1, home G (kit PR 120). Not done: the forge command that prints "not set up" with exit 0 and is sent twice.
- 2026-12-20 | gotcha | `agent-forge` in a repo with no repo-access setup, named as the ship tool in a brief
  What: three build agents were briefed to open their PR with `agent-forge pr create` in a repo where the owner had not run the repo-access setup. Each stopped at that step with the work pushed and no PR; the main session opened and landed the PRs with the `gh` fallback.
  Cost: 3 agent stops, 3 PR creates and 3 land chains in the main session at about 120k to 170k context, 1 session
  Rule: before a brief that ships, run `agent-forge pr list` once in that repo; not set up: the brief names the `gh` tail, and the owner gets one line about the missing setup.
- 2026-12-20 | gotcha | a wired value checked in a second place (post-install check)
  What: a hook matcher was changed in the installer and in the settings merge test; the post-install check still looked for the old value, so 12 distro install jobs failed and the land chain stopped.
  Cost: 1 failed CI run, 1 extra commit, about 6 main calls, 20 min, 1 session
  Rule: a brief that changes a wired value lists every place the old value is read (`grep -rn '<old value>' lib tests`), not only the files the task names.
- 2026-12-20 | cost | a build agent that also lands its PR under the 40 call cap
  What: an agent that built three trigger changes and then waited for a 12 minute check run had 2 wait calls left when it started the land (call 38 of 40).
  Cost: 0 lost work this time, 1 agent at the cap, 1 session
  Rule: a brief that ends in a land says "start the land by call 30", or the main session lands with one background chain.
- 2026-12-20 | cost | a release gate added by reading one diff took three review rounds
  What: a gate that refuses a release without a reviewer verdict was built as one diff check. Three reviewers in a row each blocked it on a different input that decides which commits the push carries: the branch moving after the gates, the local default branch being ahead of the remote, and a stale remote-tracking ref after a fetch whose exit status was thrown away. Each fix was a few lines; each round cost a full review.
  Cost: 3 review agents (about 420k agent tokens, about 30 min), 3 fix commits, 1 session, PR still not merged
  Rule: before building a gate on "what a release changes", list every input the release command itself reads to choose the pushed commits (branch ref, local base, remote ref, fetch result) and gate on that same list, each with a test; give the reviewer that list.
- 2026-12-20 | gotcha | a fail-closed test whose broken state also trips a later gate has no teeth
  What: a test deleted the local default branch to make one gate's diff fail; a mutant that turned that failure into a pass stayed green because later gates refused the same state (reviewer agent, mutation run).
  Rule: a fail-closed test breaks only the one command under test, then asserts the outcome (nothing released), not the message.

<!-- from server-b9f5f3, synced 2026-12-21 -->
- 2026-12-21 | gotcha | fail-open guard hook, decoders
  What: A decoder added to a fail-open guard crashed on malformed input (`$'\x'`) and the hook allowed the command.
  Rule: In a fail-open hook, judge the raw text first, each extra reading in its own try, a crash while judging denies, and one malformed-input test per decoder; test escaped spellings of known crash and timeout inputs.
- 2026-12-21 | gotcha | guard time budget
  What: A time budget raised as TimeoutError was swallowed by `except OSError` / `except Exception` on the way, so the check failed open.
  Rule: A budget raises a BaseException subclass.
- 2026-12-21 | cost | guard change review
  What: One guard PR took 3 differential-review passes, each finding a critical (decoder crash; decoded readings before the raw text; deep braces), and 5 fix agents.
  Rule: A guard change plans a review pass after each fix round, and its first brief lists the fail-open classes (crash, timeout, ordering) to test.
- 2026-12-21 | gotcha | agent-clean, Desktop session list
  What: Desktop session-list entries carry only an app id (`local_...`), never the transcript id, and the list tool returns the newest 20 by default.
  Rule: Never match transcripts on an app id; a delete decision needs a list proven to reach past the cut.
- 2026-12-21 | gotcha | CLI argparse, star positional
  What: `prog cmd --flag FILE` with a `nargs="*"` positional passed on the local Python and failed on CI's older Python ("unrecognized arguments").
  Rule: A single-parser CLI with a star positional uses `parse_intermixed_args`.
- 2026-12-21 | gotcha | test fixtures for crash fixes
  What: A test fixture that crashed the run on the first bad file made the "nothing deleted" cases pass without testing the fix.
  Rule: After fixing a crash case, check that every other case still fails on the old code.
- 2026-12-21 | gotcha | gh pr checks --watch
  What: `gh pr checks N --watch` right after a push exits 1 with "no checks reported".
  Rule: The land step waits until checks are registered.

<!-- retro of 2026-12-22 -->
- 2026-12-20 | cost | a side session started with the whole conversation
  What: a side session was started as a copy of a long conversation: its first reply already read 168k, where a fresh start on that server reads about 81k.
  Cost: 84 main calls at a 179k median context, 14.7M tokens, 1 session (agent-token-usage --session, agent-hiccups B3)
  Rule: a session whose own context is over 100k starts side sessions fresh with a full brief; a PreToolUse check on the start tool refuses the copy above that size.
  Kept 2026-12-22: not built; the hook on the start tool adds the worktree list and the detach line, it does not look at a copy.
- 2026-12-20 | cost | plan task size against the 40-call cap
  What: a plan sized its tasks by page; 13 of 80 build agents stopped at the 40-call cap and continuation agents followed; one task took 9 agents, another 15.
  Cost: agents read 99.7M tokens in 1,500 calls, 1 session (agent-token-usage --session; per-agent cost not measured)
  Rule: a plan check reads the task table and refuses a task that names more than 4 files or more than one page.
  Kept 2026-12-22: not built; the size rule in `token-cost` section 2 is prose only.
- 2026-12-22 | hiccup | E4 auto-mode "no verdict" after the output hook's rewrite, measured
  What: the refusal comes only in a response with 2 or more calls where one is rewritten by the output hook and another is under review: 0 of 2,589 one-call responses, 13 of 479 multi-call Bash responses in auto mode, 0 of 380 in bypass mode (4 days of transcripts). A wrapper that skips the rewrite in auto mode works on stdin tests, but two real pairs did not reproduce the refusal, so nothing shows that it helps, and it would drop the output savings in every auto-mode session.
  Cost: 28 refused calls in 8 of 11 sessions on 2026-12-21, each resent alone (agent-hiccups)
  Rule: keep the resend-alone rule (`lean-worker`).
  Kept 2026-12-22: no fix wired; measure the E4 count again after the next Claude Code update.
- 2026-12-22 | hiccup | told to hand over, went on past 250k
  What: told over 250k context to hand over, a session said "three or four calls" and made 46 more.
  Cost: 46 calls, peak context 379k, 1 session
  Rule: over 250k the next step is the hand-off itself, not an estimate of the calls left.
  Kept 2026-12-22: the context gate refuses only agents, workflows and `agent-forge pr land`; measure the next week before widening it to a project's own landing script.
- 2026-12-22 | gotcha | `mcp-share.sh` `stop()` hides a bridge that still runs
  What: `stop()` checks the port 10 times and returns 0 also when the bridge still answers after the last check, with no message (function run alone with a bridge that always answers: exit 0). Without systemd, `restart` then starts no new bridge, because `start` skips a port that answers.
  Rule: `stop()` ends with an error that names the port when it still answers.
  Kept 2026-12-22: confirmed, not fixed.

<!-- from server-b9f5f3, synced 2026-12-24 -->
- 2026-12-21 | gotcha | agent briefs, agent-secrets
  What: A browser-check agent was briefed to script an admin login, but the secret store allows those credentials only for one exact command, so the check was refused after the server and script were ready. (seen again 2026-12-23, 2 agents)
  Rule: Run `agent-secrets list` before briefing an agent on a login, and get a missing command allowed by the owner first.
- 2026-12-24 | hiccup | A1, E4 rtk hook and auto mode
  What: In auto mode the rtk PreToolUse hook rewrites a Bash command after the classifier reviewed it, so that call is refused with "gave no verdict", and so are the other calls in the same message. Every diff inspected was only an inserted `rtk`.
  Cost: 91 refused calls in 8 days in 21 sessions (33 rewritten, 58 refused beside another call), 29 on the last day in 8 sessions; most cost an extra turn (transcript count by call id)
  Rule: the rtk hook passes a command through unchanged when `permission_mode` is `auto`, or the kit measures that rtk saves more than the refused turns cost.
- 2026-12-24 | detector-gap | agent-hiccups
  What: Subagents ended their reports with `Lesson candidate:` lines, and the parent sessions filed none of them: 14 distinct candidates in one day, 0 in any inbox.
  Rule: new trigger: a subagent result holds `Lesson candidate:` and the parent never writes to an inbox, threshold 1, home GP; `show` prints the candidate lines so `/retro` can file them.
- 2026-12-24 | cost | agent-context-nudge, AGENT_CONTEXT_GATE
  What: The gate over 250k refuses only `agent-forge pr land`; a server whose releases run through its own merge script gets no gate.
  Cost: 29 of 111 merge calls in 7 days ran over 250k (15 of 41 sessions), up to 527k
  Rule: an env setting such as `AGENT_CONTEXT_SHIP` names extra ship commands that the gate treats like `agent-forge pr land`.
- 2026-12-24 | gotcha | agent-project-init, .mcp.json
  What: A repo whose Playwright MCP entry already has the current flags but an older version pin is reported as "wrote 0 items": only entries with older flags get the new pin, and agents may not edit `.mcp.json` by hand.
  Rule: `agent-project-init` should also bump the pin of an unchanged entry that has the current flags.

<!-- from server-b9f5f3, synced 2026-12-25 -->
- 2026-12-25 | gotcha | parallel reviewers share one scratchpad
  What: two review agents each exported a parent commit to `scratchpad/parent`; the second overwrote the first, whose results from that folder had to be thrown away.
  Rule: the brief of each parallel agent names its own scratch folder, by repo and commit.
- 2026-12-25 | gotcha | bash trap during `IFS= read`
  What: a trap that fires while `IFS= read` waits runs with the empty IFS, so an unquoted list in the trap's code is not split.
  Rule: set IFS inside the trap's own code.
- 2026-12-25 | detector-gap | guards and parsers built on one format
  What: a guard matched only the newest heading format; older sessions with the same content passed it unseen.
  Rule: replay a new guard on real history and count the misses, not only the hits.
- 2026-12-25 | gotcha | `git config` as a read
  What: `git config <key> --show-origin` does not read: it writes `--show-origin` as the value of the key.
  Rule: read with `git config --show-origin --get <key>`, and say so in the brief of every agent that looks at git settings.
- 2026-12-25 | gotcha | agent-clean after the Desktop app's delete tool
  What: once the app has deleted a session, a list made afterwards no longer holds it, and `agent-clean sessions <id> --yes` answers KEEP; 17 transcripts stayed on disk.
  Rule: save a fresh `agent-hiccups listed --archived` list before the app's delete tool, then run `agent-clean` within the hour.
- 2026-12-25 | cost | a module split inside a fix task
  What: an agent split an oversized module and fixed behaviour in the same task, and hit the 40 call cap in the middle of the split.
  Cost: 1 agent at the 40 call cap plus a fresh agent to finish
  Rule: the split comes first, in its own commit (its own agent when large), before any behaviour fix.
- 2026-12-25 | detector-gap | agent-secret-guard, open cases (Low)
  What: still let through: a read of a protected file after a multi-line `if ...; then cd app; fi` block and a read inside a block after a real `cd`; `json.dump(d, <stdout handle>)` in inline Python; readers behind `nice -n`, `stdbuf`, `zgrep` and `git grep`. False alarm: a `jq` object that holds `(.env|keys)`.
  Rule: after a `cd` inside a block judge both folders; add the wrappers and readers to the lists; let `(.env|keys)` pass inside an object. One failing test per case first.
- 2026-12-25 | hiccup | C10 a command for another host in a `bash` block
  What: a command meant for a production host stood in a `bash` block; the Desktop app gave it a Run button, which runs on this server, and the owner ran it on the wrong host.
  Cost: 2 calls, 419k tokens, 1 owner action, 1 session
  Rule: a command for another host goes in a `text` block with the host named above it; `bash` blocks are for this server only.
- 2026-12-25 | gotcha | a test that pins a security finding
  What: tests written for open findings failed on the fixed code: one called a function the fix removes, others assumed a page stays open.
  Rule: a finding test checks the visible result (status, stored row, blocked or not), never a function or page the fix may remove.
- 2026-12-25 | hiccup | D8 a release button that hides a second decision
  What: the button said only "release", but the release also needed an approved scanner ignore, so a second question followed.
  Cost: 656 s, 1 session
  Rule: before asking for a release, list every decision it needs and put them in the same question.
- 2026-12-25 | gotcha | a session that takes over an owner's query
  What: the next session shortened a three-part check to one part, and the check for misused accounts was lost without a word.
  Rule: carry over every part of the original check, or list the dropped part as open.
- 2026-12-25 | detector-gap | agent-hiccups, B5
  What: all 4 hits in 2 sessions were false: release words inside a `grep` pattern or in test names.
  Rule: B5 leaves out words inside a search pattern and in test output.
- 2026-12-25 | detector-gap | clean_todo.py, open cases (Low)
  What: a later table without a heading replaces the rows printed before it; when the table is the first line, the `raw` slice starts at `i - 1`, which is -1; two "TODO" in one line after "no" are read wrong.
  Rule: add the rows of a table without a heading with `maybe +=`, not to `found`, clamp the slice start at 0, and add a fixture for each case.
- 2026-12-25 | hiccup | two green PRs, red default branch
  What: one PR added a test that uses a fixed temp folder, another banned fixed temp folders in tests; each was green on its own base, and the default branch failed two suites once both were in.
  Cost: 1 extra PR and CI run
  Rule: right before a merge, compare the branch's base with the default branch; when it moved, merge it in and run the suites again, or let the branch rule "up to date before merging" enforce it.

<!-- from server-b9f5f3, synced 2026-12-26 -->
- 2026-12-26 | cost | the pull request is the agent's last call
  What: a build agent kept test, commit, push and pull request for one last call, and the call cap refused it.
  Cost: 1 extra agent, 1 session
  Rule: the brief says "open the pull request by call 30, then improve it".
- 2026-12-26 | gotcha | hook probes with HOME unset
  What: a probe that unsets HOME still finds the real home through the passwd entry, so it wrote test state into the real state folder.
  Rule: set `XDG_STATE_HOME` to a scratch folder in every hook probe and hook test.
- 2026-12-26 | cost | the main session reads the sources before the first agent
  What: a session that ran 6 pull requests in parallel read the hook sources and doc rows itself before it sent the first agent, and later reached the 250k gate.
  Cost: about 100k tokens of context before the first agent, re-read on every later call, 1 session
  Rule: one read-only agent per area returns the facts and line numbers; the briefs point at them.
- 2026-12-26 | gotcha | a deny list of regexes over shell text
  What: a hook that rewrites a shell command listed the shapes it must not touch. Two reviews in a row found new shapes that broke it. An allow list of a few shapes passed the third review and kept 116 of 119 real cases.
  Cost: 2 extra fix rounds and 2 extra reviews, 1 session
  Rule: code that rewrites or explains a shell command accepts a small list of shapes and gives a general answer for the rest; its test runs the original and the rewrite side by side on generated commands.
- 2026-12-26 | gotcha | `agent-forge pr land` in the kit repo itself
  What: the kit repo was never set up with `agent-repo-access setup`, so `pr land` refuses there and every landing uses the `gh` fallback.
  Rule: the kit's install or update step says so when its own clone is not set up.

<!-- from server-b9f5f3, synced 2026-12-27 -->
- 2026-12-27 | cost | main sessions work on past the 200k reminder
  What: three coordinating sessions went on at 230k to 362k; in two of them the hook had warned and the owner never got the offer of a fresh session before a release or a follow-up. All ran before the edit gate at 250k was installed (2026-12-26).
  Cost: 167 main calls, about 45M tokens, 4 sessions; 3-day report: median 220k per main call, 1972 of 2577 over 150k (agent-token-usage)
  Rule: measure again one week after the edit gate; median still over 150k: set the default gate to 200k, and let a release or merge command over 200k refuse until a handover note exists.
  Kept 2026-12-27: measure about 2027-01-02; the gate stays at 250k until then.
- 2026-12-27 | gotcha | open limits of the wait guard after its fourth review
  What: accepted for now. These pass: `pgrep -f x | xargs --max-args 1 kill` (only short options with a value are known), a long sleep after an inner loop has ended, a kill started by `find -exec`, `flock`, `watch` or `coproc`. Refused by mistake: `ls !(a|killall)`.
  Rule: fix the long `xargs` options and the sleep after an inner loop with the next change of `wait-guard.py`; leave the rest, it is an accident guard.

<!-- from server-28c40e, synced 2026-12-27 -->
- 2026-12-25 | gotcha | `agent-stack-update` after a hand fast-forward of the kit clone
  What: the updater compares the clone with origin; a clone already moved to the merged version reports nothing new, so that version is never installed.
  Rule: compare the installed version with origin, not the clone's HEAD.
- 2026-12-25 | hiccup | rtk hook in auto mode
  What: the rtk hook rewrites a compound command after auto mode reviewed it, so the command gets no verdict and is sent again; an earlier retro counted 32, text rules did not stop it (seen again 2026-12-27).
  Cost: one resend each, seen again in 1 session
  Rule: the hook leaves compound commands unchanged in auto mode.
- 2026-12-26 | cost | full test suite on a server short of memory
  What: a full test run started at about 800 MB available and no swap ran the server out of memory; the database stalled, 895 tests failed for no code reason, and a live service on the same server lost its database connection for a moment.
  Cost: 21 minutes of tests and one more gate run; source: kernel log and the gate output
  Rule: under 1.5 GB available, run the suite with half the test parallelism and a watchdog that stops it on low memory; that run passed with 231 MB as the lowest.
- 2026-12-27 | detector-gap | failed background run not found
  What: a task notification with status failed is no trigger for the hiccup detector: two failed background releases and one failed background landing were missed.
  Cost: 982 s for the landing alone, 2 sessions
  Rule: count a task notification with status failed as a failed run.
- 2026-12-27 | detector-gap | "no verdict" refusals counted as failed checks
  What: a call that auto mode refused with "no verdict" never ran, but the detector counts it as a failed check.
  Cost: 4 false hits, 1 batch of 5 sessions
  Rule: leave "no verdict" refusals out of the failed checks; count them as resends.
- 2026-12-27 | cost | goal hook wakes a session that has only accepted open rows
  What: after the owner accepted the open rows, the goal hook still woke the session 22 times; seen before.
  Cost: 21 calls, 9.2M tokens, 1 session
  Rule: a row the owner accepted as open does not hold the goal open.
- 2026-12-27 | cost | PR of a repository that is not the session's
  What: `bind_pr` for another repository waited for a permission each time.
  Cost: 382 s, 2 sessions
  Rule: start the session in the checkout of the PR's repository, or read the PR with the forge's command line tool.
- 2026-12-27 | cost | work goes on in a large context
  What: 4 of 5 sessions in one batch went over 200k tokens and 2 released above it; an edit was refused at 385k after the owner's go-ahead.
  Cost: 146 s for the refused edit, 5 sessions
  Rule: start fresh before a release or a new piece of work above 200k, and before asking for the go-ahead.
- 2026-12-27 | hiccup | open points vanish between TODO tables
  What: a later TODO table replaces the earlier one and drops optional decisions and "not seen" notes; seen before.
  Cost: 13 or more points, 6 sessions
  Rule: each new table carries every open row of the last one, or names the file that now holds it.
- 2026-12-27 | tool surprise | plain tool calls take over a minute
  What: plain calls took 74 to 151 s in several sibling agents in the same minutes; the cause is not proven, the auto-mode classifier is suspected.
  Cost: 74 to 151 s a call, 1 batch of 4 sessions
  Rule: when siblings slow down together, note the times and look for a shared cause before changing the command.
- 2026-12-27 | cost | agents stop at the 40-call cap
  What: agents reached the cap before their last step, often the browser look; seen before.
  Cost: 4 agents in 2 sessions, and more in another batch
  Rule: give the browser look its own agent, or plan it before call 25.
- 2026-12-27 | hiccup | refused waits and hidden exit codes
  What: a wait in the foreground, or a background command that ends in another command's exit code, is refused and sent again; seen before.
  Cost: 453k tokens and 9 s in 2 sessions, seen in 2 more batches
  Rule: a background command ends in its own exit code, and the wait is the completion notice.
- 2026-12-27 | cost | a worker waits for file permissions
  What: a worker in `acceptEdits` mode asked for each edit, because the root of its worktree was not an allowed folder.
  Cost: 1,315 s, 1 session
  Rule: the launcher checks that the worktree root is an allowed folder before the worker starts.
- 2026-12-27 | gotcha | cleanup report and two paths without a test
  What: the cleanup report passes a bare branch name to `git ls-remote --heads`, so another branch with the same last part can match; the free-port search and unpacking as real root have no test.
  Rule: ask for `refs/heads/<name>`, and add a test for each of the two paths.
- 2026-12-27 | gotcha | rebase in a public repo
  What: a rebase rewrote the committer to the server's git identity, which holds a host name, on a commit meant for a public repo.
  Rule: pass the public identity to the rebase as well as to the commit, and check `git log --format=%ce` before the push.
- 2026-12-27 | gotcha | stop_session and server memory
  What: stopping a session only interrupted its running turn and freed no memory.
  Rule: do not count on stop_session to free memory; wait, or end the session.
- 2026-12-27 | gotcha | grep wrapper in the AI tool's shell
  What: the wrapped `grep` skipped binary files, so a search of them returned nothing.
  Rule: use `command grep` when binary files matter.
