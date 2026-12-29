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
- 2026-12-20 | detector-gap | agent-token-audit
  What: its "descriptions" budget line showed 3,481 tok while the real skill listing of a session was about 8,100 tok: built-in, desktop app and account skills are not counted.
  Rule: measure the listing from the `skill_listing` record of a transcript, or add those sources to the audit.
  Kept 2026-12-29: needs a kit code change, not built yet.
- 2026-12-20 | gotcha | the kit's MCP share step and a config file that is a link into a tracked repo
  What: the update rewrote the project MCP file; here that file is a link into a tracked config repo, so the repo stayed dirty with a change nobody committed, and that repo's direct-commit path refused the next rule edit (it went through a PR instead).
  Rule: after a kit update, run `git status` in the repo a linked config file points into, and commit or hand over what the update changed.
  Kept 2026-12-29: needs a kit code change, not built yet.

<!-- from server-b9f5f3, synced 2026-12-20 -->
- 2026-12-20 | hiccup | A11 secret guard: a substitution inside a double-quoted string flips the quote pairing
  What: the reported `jq` denial did not come from the program rule. The command echoed a double-quoted string that held a substitution whose inner command had single quotes around a double quote; the tokenizer replaced the substitution without closing the string, the pairing flipped for the rest of the line, and the `jq` program after it was cut into pieces. A build agent briefed from the retro's description could not reproduce it in a fake home; the replay of real commands found the shape. A first fix was held back: with it two crafted commands went from deny to allow.
  Cost: 1 of 31 denials in 7 days of commands (replay), 1 extra build round of 26 calls, 1 fix parked on a local branch
  Rule: a guard fix starts from the real refused command, replayed through the guard, before the build brief is written; the pairing fix gets its own PR with its own review and replay.
  Kept 2026-12-29: needs a kit code change, not built yet.

<!-- from server-b9f5f3, synced 2026-12-21 -->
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
- 2026-12-24 | detector-gap | agent-hiccups
  What: Subagents ended their reports with `Lesson candidate:` lines, and the parent sessions filed none of them: 14 distinct candidates in one day, 0 in any inbox.
  Rule: new trigger: a subagent result holds `Lesson candidate:` and the parent never writes to an inbox, threshold 1, home GP; `show` prints the candidate lines so `/retro` can file them.
  Kept 2026-12-29: needs a kit code change, not built yet.
- 2026-12-24 | cost | agent-context-nudge, AGENT_CONTEXT_GATE
  What: The gate over 250k refuses only `agent-forge pr land`; a server whose releases run through its own merge script gets no gate.
  Cost: 29 of 111 merge calls in 7 days ran over 250k (15 of 41 sessions), up to 527k
  Rule: an env setting such as `AGENT_CONTEXT_SHIP` names extra ship commands that the gate treats like `agent-forge pr land`.
  Kept 2026-12-29: needs a kit code change, not built yet.
- 2026-12-24 | gotcha | agent-project-init, .mcp.json
  What: A repo whose Playwright MCP entry already has the current flags but an older version pin is reported as "wrote 0 items": only entries with older flags get the new pin, and agents may not edit `.mcp.json` by hand.
  Rule: `agent-project-init` should also bump the pin of an unchanged entry that has the current flags.
  Kept 2026-12-29: needs a kit code change, not built yet.

<!-- from server-b9f5f3, synced 2026-12-25 -->
- 2026-12-25 | detector-gap | agent-secret-guard, open cases (Low)
  What: still let through: a read of a protected file after a multi-line `if ...; then cd app; fi` block and a read inside a block after a real `cd`; `json.dump(d, <stdout handle>)` in inline Python; readers behind `nice -n`, `stdbuf`, `zgrep` and `git grep`. False alarm: a `jq` object that holds `(.env|keys)`.
  Rule: after a `cd` inside a block judge both folders; add the wrappers and readers to the lists; let `(.env|keys)` pass inside an object. One failing test per case first.
  Kept 2026-12-29: needs a kit code change, not built yet.
- 2026-12-25 | detector-gap | agent-hiccups, B5
  What: all 4 hits in 2 sessions were false: release words inside a `grep` pattern or in test names.
  Rule: B5 leaves out words inside a search pattern and in test output.
  Kept 2026-12-29: needs a kit code change, not built yet.
- 2026-12-25 | detector-gap | clean_todo.py, open cases (Low)
  What: a later table without a heading replaces the rows printed before it; when the table is the first line, the `raw` slice starts at `i - 1`, which is -1; two "TODO" in one line after "no" are read wrong.
  Rule: add the rows of a table without a heading with `maybe +=`, not to `found`, clamp the slice start at 0, and add a fixture for each case.
  Kept 2026-12-29: needs a kit code change, not built yet.

<!-- from server-b9f5f3, synced 2026-12-26 -->
- 2026-12-26 | gotcha | `agent-forge pr land` in the kit repo itself
  What: the kit repo was never set up with `agent-repo-access setup`, so `pr land` refuses there and every landing uses the `gh` fallback.
  Rule: the kit's install or update step says so when its own clone is not set up.
  Kept 2026-12-29: needs a kit code change, not built yet.

<!-- from server-b9f5f3, synced 2026-12-27 -->
- 2026-12-27 | cost | main sessions work on past the 200k reminder
  What: three coordinating sessions went on at 230k to 362k; in two of them the hook had warned and the owner never got the offer of a fresh session before a release or a follow-up. All ran before the edit gate at 250k was installed (2026-12-26).
  Cost: 167 main calls, about 45M tokens, 4 sessions; 3-day report: median 220k per main call, 1972 of 2577 over 150k (agent-token-usage)
  Rule: measure again one week after the edit gate; median still over 150k: set the default gate to 200k, and let a release or merge command over 200k refuse until a handover note exists.
  Kept 2026-12-27: measure about 2027-01-02; the gate stays at 250k until then.
- 2026-12-27 | gotcha | open limits of the wait guard after its fourth review
  What: accepted for now. These pass: `pgrep -f x | xargs --max-args 1 kill` (only short options with a value are known), a long sleep after an inner loop has ended, a kill started by `find -exec`, `flock`, `watch` or `coproc`. Refused by mistake: `ls !(a|killall)`.
  Rule: fix the long `xargs` options and the sleep after an inner loop with the next change of `wait-guard.py`; leave the rest, it is an accident guard.
  Kept 2026-12-29: needs a kit code change, not built yet.

<!-- from server-9c11a1, synced 2026-12-29 -->
- 2026-12-25 | gotcha | retro clean up, desktop session delete
  What: The app refused to delete or archive four idle, finished sessions; the four were the ones with Remote Control on, the two without it were deleted at once.
  Rule: Before the clean up, read `remoteControlActive` in the session list and ask the owner once to let you switch it off for the sessions to delete; still refused: look for a hung background command under that session's process (here a `grep` with an empty file list, 24 h). Renew the session list (`agent-hiccups listed`) right before the app delete, else `agent-clean` keeps the transcripts of the deleted sessions.
- 2026-12-25 | gotcha | input limits for an untrusted-file parser
  What: The first set of limits passed all tests, yet a stress run of files the limits accept crashed the VM (stack overflow) and an adversarial review found three more inputs of 11 to 45 s.
  Rule: Before committing a limit on parser input, build the largest file it still accepts, one per limit, measure time and memory in a separate process, and cap recursion depth apart from total work.
- 2026-12-25 | gotcha | systemd-run --scope around a sudo wrapper
  What: A memory cap set with `systemd-run --scope` did not hold the process that a script started through sudo; two probes reached 1 GB over a 700 MB cap.
  Rule: Put the memory guard inside the probe itself (ulimit or an RSS check), never only around a wrapper that uses sudo.
- 2026-12-25 | gotcha | a byte cap taken for a time cap
  What: A total-bytes cap on vector uploads was approved with "about 4 s", measured on dense files; the review then built files where 1 MB took 8 s, because the parser outlined each stroke and its time followed coordinate size, not bytes.
  Rule: Before proposing a size cap as a time limit, read what the parser computes per element and time the input that is worst for that step, not only the densest one.
- 2026-12-25 | gotcha | a precheck that copies a parser's rounding can be bypassed
  What: A check meant to predict which arcs a parser would draw as nothing passed review and two fuzz seeds; a third seed still found a way past it, and the original crash came back. Giving the parser a larger stack and counting commands by kind closed it.
  Rule: When a guard must predict a library's rounded result, do not mirror the arithmetic: bound the input by something exact (count, length) and give the library room for the worst case. Fuzz any guard with several seeds before calling it closed.
- 2026-12-25 | gotcha | a size bound proven from the attributes the guard reads
  What: A bound on nested viewport sizes passed two security reviews and a property test, but the parser also stores x + width as a 32-bit float; a far-off x made each level read back twice as wide, so 104 KB passed the limits and would have made 245 million curves.
  Rule: Fuzz a parser guard with every attribute the parser reads on an element, not only those the guard reads, and compare the size the parser ends up with, not only the final count.
- 2026-12-26 | gotcha | a finished fix left uncommitted in a worktree
  What: A session wrote and tested a one-line bug fix, said "I'll open the PR", then ended on other work. The change sat uncommitted for 7 weeks; its branch looked merged (0 commits ahead), so a branch-only clean up would have dropped it with the worktree.
  Rule: When clearing old worktrees, read each dirty diff and search the default branch for it before removal; never judge by commits ahead alone. A session that promises a PR later writes the open row down first.
- 2026-12-29 | hiccup | E5, C9 parent woken by child sessions
  What: Two parent sessions were woken 40 times by a chain of child sessions (child, its parent, the grandparent), about 4 of them with something the owner had to do; `detach_session` was never called. All ran before the linked-session rule of 2026-12-27.
  Cost: about 2100 s, 10.7M tokens, 2 sessions (agent-hiccups)
  Rule: Never build a second relay level: a child that starts its own child detaches it, and the grandparent is told nothing. Measure again after 2027-01-02.
- 2026-12-29 | detector-gap | agent-hiccups
  What: No trigger caught: (a) a context reminder followed by new agent starts in the same session; (b) a resume after a long pause that wrote over 150k tokens to cache again (4 times, 957k tokens); (c) a stopped or relaunched run of the same gate script.
  Rule: new trigger: cache creation over 150k on a call that is not the first, threshold 1, home G. (a) and (c) after a second sighting.
- 2026-12-29 | gotcha | `find ! -user X` names files that vanish
  What: With `-ignore_readdir_race`, a file that vanished during the scan was still printed as another owner's: the failed stat makes `-user` false, so `! -user` is true (6 of 300 runs under heavy churn).
  Rule: Put a positive stat test such as `-links +0` before a negated one in a `find` that runs beside other writers.
- 2026-12-29 | detector-gap | tests/clean-test.sh, a check that never runs
  What: `tests/clean-test.sh` calls `hasnt`, which that file does not define: "command not found" is printed, the check is not counted, the suite stays green.
  Rule: Define `hasnt` there; a shell suite fails on "command not found" or on a wrong number of checks.

<!-- from server-28c40e, synced 2026-12-29 -->
- 2026-12-27 | gotcha | kit PR pushed without shellcheck
  What: shellcheck is not installed on the build host, so a warning in a changed test showed only in CI and stopped the lint job before its tests.
  Cost: one extra CI run, 1 session
  Rule: when the linter CI runs is missing on the host, run the pinned one before the push or say in the PR that lint is unproven and watch it first.
- 2026-12-27 | gotcha | deploy guard as a delete-list was blocked twice
  What: a step that deleted the paths a bad build could plant before a deploy was blocked twice in review, each time for a path it missed.
  Cost: two blocked reviews, 1 session
  Rule: guard a deploy tree with an allow-list: keep only tracked files and the named build outputs, delete everything else; never list what to delete.
- 2026-12-27 | cost | token-cost, order of review and full gate
  What: the full gates were started alongside the review, so a one-clause doc finding forced a second run of all of them.
  Cost: about 33 min of extra gate time (three gates of about 11 min each; source: gate output timestamps), 1 session
  Rule: run the review first, apply its findings, then start the full gate once on the final tree.
- 2026-12-28 | cost | token-usage main-context
  What: main session context median 203k per call (agent-token-usage). (seen again 2026-12-29: median 191k, 1508 of 2078 main calls over 150k; 20 of 38 audited sessions worked on past 200k after the notice, 5 met the 250k edit refusal before their last edit and needed a hand-over session)
  Cost: 2753 of 3695 main calls read over 150k
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
- 2026-12-28 | cost | token-usage file-reads
  What: 599 whole-file reads over 5 KB and 2 repeat reads (agent-token-usage).
  Cost: each stays in the context and is re-read on every later call
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
- 2026-12-29 | tool | agent-cpu-gate, a heavy run that waits for memory holds the start queue
  What: `agent-cpu-gate run` keeps the machine-wide gate lock while it waits for memory (admit loops inside the flock), so every other shell command of every session waits 600 s and is refused, although the header says memory never holds a plain shell command.
  Cost: two 600 s holds in one session and a full suite that never started in 21 min (source: hook messages, ps etimes), 1 session; other sessions on the server were held too
  Rule: in `run`, wait for memory outside the gate lock (release it between samples), or take the lock only for the CPU check; until fixed, start a heavy run only when `agent-cpu-gate status` says free.
- 2026-12-29 | cost | session briefs, a waiting session whose task another session takes over
  What: a session started for heavy runs waited at a closed memory gate through 7 status reads; when the gate opened, another session had done the first step and a newer one had started on the rest in its own worktree, and the brief of the waiting session named neither.
  Cost: 7 gate reads and about 25 tool calls in 1 session for no run of its own (source: this session's transcript); the overlap was found only by a peer list and the tail of the shared evidence file
  Rule: a session that resumes after a wait lists its peer sessions and reads the tail of the shared evidence file before its first heavy step; whoever starts a replacement session tells the waiting one to stop.
- 2026-12-29 | hiccup | A11 start gate, memory alone holds agent starts
  What: with CPU at 5 to 18% and memory over its limit, each agent start waited 600 s and was refused, the resend too; idle AI sessions held 3.4 to 4.9 GB of 7.5 GB in 21 to 31 processes; a heavy run sent under the floor was killed (exit 137) and the server stalled and restarted.
  Cost: 15 held starts in 5 sessions (about 9,000 s), about 3,050 s lost to the restart, 7 sessions cut off (agent-hiccups, transcripts)
  Rule: when memory alone is over the limit, refuse an agent start at once with the numbers, the idle sessions and their memory, and "small task: do it here"; a parent stops each child session once it has reported.
- 2026-12-29 | hiccup | A11 wait guard, background command that hides its exit code
  What: a background command ending in `; echo "exit $?"` or `| tail` was refused and sent again, once in each of 15 sessions; in agents the same form followed by `; date` passed.
  Cost: 15 resends at 140k to 290k context, about 3M tokens (agent-hiccups)
  Rule: state the accepted form in one always-loaded line, and make the guard judge main sessions and agents alike.
- 2026-12-29 | hiccup | B3 startup context
  What: every session starts at 78k to 86k before its first action (skill list about 66 KB, instructions 52 KB, connector instructions 33 KB), while agent-token-audit counts 5.6k plus 3.4k and passes.
  Cost: 38 of 38 sessions; about 7M of one session's 21.9M tokens (agent-hiccups)
  Rule: token-audit measures the first request of the newest transcript and names its largest records; the owner switches off unused plugins, skills and connectors.
- 2026-12-29 | hiccup | A11 call cap, the 40th call holds the report or the commit
  What: the cap refused the call that held the report write, the last test run or the commit in 15 agents of 6 sessions; the parent or a fresh agent did it again.
  Cost: one successor alone 2.9M tokens and about 2,000 s (agent-hiccups)
  Rule: the cap lets one write to the result file named in the brief and one commit pass, and says "write the report and commit now" at call 32.
- 2026-12-29 | cost | agents started only to wait
  What: leads started 9 agents whose only job was to poll a background job; other agents waited in repeated 170 s or sleep calls, and a reviewer started beside its builder waited 2,400 s for a report that never came.
  Cost: about 2.0M tokens for 9 waiters; 2,816 s and 974k in one agent (agent-hiccups)
  Rule: a lead starts the long job in the background, ends its turn and goes on at the notice; never an agent to wait; a reviewer starts only after the builder's hand-back.
- 2026-12-29 | cost | child sessions told late to report to the owner
  What: "report to the owner yourself" was sent after the start, or the child was started with a wake-up and detached right after; the parent woke at 200k to 300k for nothing in 6 sessions.
  Cost: about 0.9M tokens in one wake-up, a 39 min delay in another (transcripts)
  Rule: the first brief names who the child reports to; no wake-up unless a step of the parent waits on it.
- 2026-12-29 | cost | retro, session list retyped by the model
  What: the retro needs the app's session list as a JSON file, so the model types it again (41 sessions, about 8k output tokens; 4k characters in an earlier run).
  Cost: one write of about 8k tokens per retro (this session)
  Rule: `agent-hiccups listed` reads the newest session-list result from the running session's transcript.
- 2026-12-29 | hiccup | C10 a plan shown before a fact check
  What: a plan for a schema, access and release change went to the owner before any check against the code; the owner answered "revalidate" three times and the plan was rewritten.
  Cost: about 520 s and two plan rounds at 214k to 263k context (transcript)
  Rule: before a gate-hit plan is shown, one read-only agent checks its facts against the code.
- 2026-12-29 | gotcha | agent-cpu-gate status as the last command of a chain
  What: `status` exits 1 when it answers "busy", so a chain that ends with it is reported as failed; counted as tool errors or failed checks in 5 sessions.
  Rule: `status` exits 0 whenever it answers; a flag asks for the busy exit code.
- 2026-12-29 | detector-gap | agent-hiccups
  What: a hook refusal after a 600 s queue wait, a "no verdict" resend after a command was rewritten, and code edits made by a script inside a shell call (the report says "first edit None") are not findings.
  Rule: new triggers: refusal text "waited 600 s", threshold 1, home G; "no verdict", threshold 2, home G; shell writes count as edits.
- 2026-12-29 | cost | retro, the apply sessions could not start
  What: a retro over 38 sessions took 11 audit reports of up to 60 lines into its own context and passed 250k before the apply step; the apply sessions were then refused, because a turn woken by agent notices may only propose a session, and a proposal takes no folder. `agent-hiccups done <8 characters> --fp <IDs>` failed for all 21 sessions while `done` with full ids worked.
  Cost: 265k context at the apply step, one extra owner turn to start three sessions (this session)
  Rule: audit agents write their report to a file and return ten lines; the retro asks the owner for the apply go-ahead in the same reply as the ranked table, and starts the apply sessions in the owner's next turn; `done --fp` accepts a unique start of an id.
- 2026-12-29 | gotcha | apply session, coverage check on merged work only
  What: an apply session checked each lesson against the merged pull requests only; an open pull request of another session already held two of its items, found only when the first own pull request was listed, after an agent had built both again.
  Cost: one agent run of about 10 minutes thrown away, one stop, a renumbering of new step IDs (1 session)
  Rule: a coverage check lists the open pull requests and their branches first (`agent-forge pr list`), then the merged ones; a brief that says "check the merged ones" names the open ones too.
- 2026-12-29 | cost | apply session, the coordinator reads and briefs itself
  What: an apply session for 18 entries started at about 85k, did the coverage check and wrote eight brief files itself, and passed 200k when its first pull request opened; the hand-over to a fresh session then needed an owner click, because a turn that a notice started may only propose a session.
  Cost: about 45 main calls between 90k and 202k (the session's own count)
  Rule: an apply session over more than 5 entries hands the coverage check to one read-only agent that returns a table, writes one shared brief plus three lines per agent, and names the hand-over point (after the first wave is started) in its first plan.
- 2026-12-29 | gotcha | agent brief, a new module needs a workflow edit the brief forbids
  What: a brief asked for a new sibling module and forbade any workflow edit, but a workflow lists the siblings by name in two path lists; the agent read the code for 15 calls, stopped and built nothing.
  Cost: one agent run (about 79k tokens, 15 calls) and a second start with a corrected brief, 1 session
  Rule: before a brief asks for a new installed file, grep a sibling's name in the workflow files; the parent makes that edit first and the brief says it is done.
- 2026-12-29 | cost | agent briefs, code and its doc lines in one 40-call brief
  What: three builders of hook changes each reached the 40-call cap with the code committed and the doc or rule lines left (6 to 8 lines each); each needed a second small agent, and two reviews then blocked on the code, so the doc text was written before the design was final.
  Cost: 3 extra agent starts of about 41k to 45k tokens and one more parent wake-up each (agent usage lines), 1 session
  Rule: a hook or guard change is split at the brief: one agent for code and tests, the review, then one small agent for every rule and doc line that states the behaviour.
