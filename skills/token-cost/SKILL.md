---
name: token-cost
description: "Token cost and agent-work rules. Load before planning a multi-step task, before any Agent call (size, brief, resume, fix round, worktrees), and before a ship, a full gate, a check you have run by hand before or a command handed to the owner."
---

# Token cost

Every model call reads the whole context again. Cost = calls x context per call. Cut the calls, keep each context small.
These rules beat a plugin skill's advice on agent size, briefs, resume and parallel runs. Each `Why` is a measurement from a real server (2026-11 and 2026-12).

## 1. Plan for cost before acting

- Multi-step task: in the plan, name the phases, one agent per phase, and the checks you will run. Pick the path with fewer calls for the same result.
- New feature or ship: start a fresh session (`/clear` or new) that reads only the plan or state file, never a whole handover. Why: main context 271k per call at the median, 164k after a compaction, 89k fresh; one day's 93 calls would have read 17.3M instead of 24.3M.
- Context over 150k before a ship: `/clear` first, or hand the ship to one agent. The owner's word per merge still applies. Why: 14 PRs in one session, about 3.2 ship-step calls each at about 237k context.
- Each agent result or background notice is one read of the parent's context. Several ships ahead: `/clear`, or one agent for all of them. Why: 106 of 117 calls read 150k+. The same check in several repos: chain them in one background call (or one agent) that reports once. Why: three per-repo gates woke the session 12 times for text-only "Waiting." turns, about 4.3M tokens.
- `/goal`: rewrite each done-condition item only the user can check (their own look, a login you lack) into one the session can prove (gate passed, ship done, screenshot sent). When only such items are left, say once that they need `/goal clear`, then end each later wake-up in one line without restating. Why: a goal that included the owner's own look woke one session 34 times after the work was done: 325 calls, 85.8M tokens, 46% of its main tokens.
- Request wrapped up with context over 150k: offer a fresh session for the next request first (`MAIN.md` section 7). Why: one session carried 14 requests and 5 compactions with no fresh start: 749 calls at a 253k median context, 187M tokens.
- Tool schemas: load only what the next step needs, in one `ToolSearch` with exact names. A browser look goes to a subagent. Why: 30 schema loads were re-read for 9.7M tokens before a compaction dropped them.

## 2. Subagents: parallel, size, brief, resume

- Parallel by default (owner rule, decision 44): steps that share no file and need no result from each other go out as subagents in one message: search, research, review, tests and code edits. This beats superpowers' "never dispatch multiple implementation subagents in parallel"; its per-task review stays. In the plan, mark each task with the tasks it waits for.
- In order, never parallel: steps that edit the same file, schema, migration or lockfile; a step that needs another's result; integration (one branch at a time); ships. A single read or command is a batched call, not an agent.
- Parallel writers: one worktree per agent from the plan branch, plus the isolation rules below. No worktree possible: in order.
- CPU gate: a hook measures total CPU before each new agent, waits up to 20 s, and refuses it over 50%. Running agents go on. Refused: dispatch again after the next agent reports; no agent running: do the step in this session. Never retry in a loop, never stop a running agent for CPU. The gate sees the CPU at the start only: agents sent together can pass it and get heavy later (heavy runs: section 3).
- One agent, one deliverable, about 40 tool calls or 150k context at most. Larger: split it in the plan. An agent at the cap reports done and left; a fresh agent continues from that report. Why: agents with 80+ calls took 69% of agent tokens; calls after an agent's 40th read 239k each against 131k before.
- Size by files, not by page or phase: split a task that touches more than about 4 files (or more than one page or component) before dispatch, and every brief says "stop at 40 tool calls, even mid-task, and report done and left". The brief line is the cap: a `maxTurns: 3` frontmatter cap stopped a test agent after 3 calls, but the parent got only a turn-limit notice with no done/left report, so a frontmatter cap is at most a backstop well above 40 (untested: whether a resume gets a fresh budget, and whether parallel calls in one message count as one turn). Why: tasks sized per page or phase still ran over: 37 of 94 agents passed 40 calls and read 159M of 258M agent tokens; the largest ran 82 calls.
- Parallel agents: the brief names each agent's own dev server port, test database (name or partition), demo users and worktree, and the only files it may edit. A shared fixture or shared text change is done once, before the parallel phase. Why: agents sharing one port, one test database and the same demo logins broke each other's checks and looks; one overwrote a test another had committed.
- Agents in worktrees: each gets its own scratch subfolder and writes probe files only inside its own worktree. No `git stash` (one stash stack for every worktree): a WIP commit instead. Before integrating: `git status --short` in that worktree. A hook check wired in a worktree runs the main checkout's hook script: run a new check by hand once. Commit controller edits before dispatching a reviewer on the same checkout, or tell the reviewer what is staged. Why: two agents overwrote one scratchpad; a stray probe test reached a task worktree; a staged controller change showed up in a read-only review.
- An agent is a context too: a brief with several phases (build, figures, docs, translations) gets one agent per phase, each given the previous summary. Why: one build agent ran 237 calls up to 622k context.
- Every brief names the files with line ranges (`graphify def|callers`, or `grep -n`) and the acceptance check, and says:
  - read by `offset`/`limit`; never print a whole file over 5 KB; never read the same lines twice. Why: 5,605 file prints, 1,089 whole-file reads and 522 repeat reads put about 10.5M tokens into agent contexts.
  - independent commands and reads go in one message. Why: 72% of agent calls carried one tool call.
  - long checks (gate, full test run): output teed to a file (`<cmd> 2>&1 | tee <file>`), wait for the completion notice, then read the result line from the file; never poll it. The harness moves a foreground command to the background after about 180 s whatever its timeout, so "foreground with a timeout" does not hold. A subagent that must wait for its own background check waits in one call per about 170 s, `timeout 170 sh -c 'until [ -e <file>.done ]; do sleep 10; done'`, never a bare `until` loop (it is moved to the background too) and never repeated short checks. Why: a 4.6-min gate run that way became a background job anyway; 67 parent calls (17.7M) woke on an agent's interim notice and did nothing; later, 7 subagents in one session still hit the 180 s cut and two waited with bare `until` loops.
- `lean-worker` already carries these brief rules: its brief needs only the task, files with lines and the check. It also has `maxTurns: 60` as a runaway backstop: an agent stopped there sends no report, so ask it for done and left.
- Which agent: read-only search: Explore (starts at about 23k). Edit or doc work that needs no MCP tool, skill or subagent: `lean-worker`, with `model` (and `effort` where the Agent tool takes it) in the call. Else general-purpose (starts at about 60k). Measure `lean-worker`'s first-call context on first use and record it as a `cost` lesson.
- Fix round: resume the implementer only while it ended under 150k; over that, a fresh agent gets the finding with files and lines. Why: one fix wave of 42 calls cost 10.8M at 258k per call; fresh agents of that length average 158k.
- A reviewer's cannot-verify item: resolve it with a failing-first test in the fix round, never by reading code; the implementer stops if that test passes. Why: a controller "confirmed" one by reading a dependency and was wrong.
- Bug report: a subagent reproduces it first (test, script, or a real browser for UI), with test data. The main session does not debug by reading code and logs. Why: 44 main calls (14.2M) before one local browser run found the cause.

## 3. Checks, ships and repeated runs

- Before a full gate: the touched toolchain's fast checks (lint, the touched app's tests) and ask "what re-breaks this". Then one gate run, read by its FAIL/WARN lines and summary. Why: 4 gate runs and 2 revalidate passes for one feature.
- Ship tail (after push, PR and review PASS): `agent-forge pr land N`: one call that waits for checks and merges, first failure stops it. Never checks, waits and merge as separate calls. Why: 10 and 12 calls on those steps in two sessions; one chained call took 2.
- Several sessions on one repo: one ships at a time; say which session holds the merge before `pr land`. Why: a land waited 23 to 28 min and was refused 3 times because another session merged meanwhile.
- Heavy runs (full suite, gate): measure load in the foreground right before each one (`agent-cpu-gate status`: one line, exit 1 over 50%), then dispatch; integrate one branch at a time; start no agent's gate while an integration runs. Announce a ship only after the main checkout's own gate: a worktree's green gate used its own database. Why: a background load check missed a running writer; heavy tests failed on time beside other worktrees' runs. A multi-repo release on a server that also runs CI: every repo's local preflight before the first default-branch push, or wait for the pushed pipelines' test jobs; after a red release, check load before a re-run. Why: preflight plus two release pipelines pushed a 4-core box to load 82, and three repos failed on timeouts.
- The same check run by hand a third time (CI state, a live page, a dashboard query): write one script for it (repo `scripts/`, or `~/.local/bin` for server checks) and capture a `cost` lesson. Why: 228 and 127 hand runs in 30 sessions.

## 4. Not a cost

Reviews (116 agents under 30 calls: 8% of agent tokens) and test output (about 1,000 characters per run). Never cut a review or wrap test output to save tokens.

## 5. Measure and learn

- `agent-token-usage` (last 7 days; `--project <path>`, `--days N`, `--json`) shows calls, context per call, agents over 40 calls, whole-file and repeat reads, one-tool calls, schema loads and repeated hand runs. `--lessons` prints draft `cost` entries.
- A step cost far more than it should: capture a `cost` lesson (`/lesson` skill), with the numbers.
- After a cost rule or script is promoted, the next `agent-token-usage` run must show the drop. No drop: rework or drop the rule.

## 6. Tool and shell gotchas (put the relevant ones in briefs)

- Edit: never end `old_string` or `new_string` on whitespace; end the match on the next word. After deleting a whole line or a temporary revert: `git diff --stat <file>`. Why: dropped trailing spaces and joined lines, 4 times in two sessions.
- Shell: a command after a heredoc terminator goes on its own line, never starting with `;`. Wait on a PID or an output file, never `pgrep -f` in a loop (it matches its own shell). Root check: `id -u`, never `$EUID` or `$UID` (bash takes them from the environment). rtk: write paths literally (it rewrites the first command and loses `VAR=`); confirm "No such file" with `ls`; grep a test summary only from `rtk bypass <cmd>` output. Under `pipefail`, test a line with a command that reads all input (`sed -n 1p`), never `grep -q` in the pipe (exit 141). Why: each cost an extra call or a wrong verdict.
- Hooks: a hook added to `settings.json` is live in the running session at once, so write every settings change before wiring a guard over it, then prove the guard with a harmless probe. A guard takes its engine path from the environment only when that path exists, else from a tracked path, and denies when neither exists. Before removing a path an env var names, read `/proc/<pid>/environ` of the long-lived host process (it hands its start env to every new session). Why: a guard blocked the next settings edit; a removed path blocked every call in old and new sessions; a fallback to an untracked link let every command through in a worktree.
- Copied code: before committing a copied tree, measure it against the gate's size caps; a frozen third-party snapshot goes under `vendor/` (the size check skips it). Why: 16 copied files were refused as new and oversize.
- Forgejo Actions: a run "waiting" with idle runners can be held by an older "blocked" run in the same `concurrency` group (a failed job, later jobs left "created"). List runs (`GET /api/v1/repos/<o>/<r>/actions/runs`) and cancel the blocked one (`POST .../actions/runs/<id>/cancel`, 204). Why: a release run waited 2 hours with no log line.

## 7. Handover to the owner

- A command line handed to the owner: check `git merge-base --is-ancestor <fix> HEAD` in the path it will run in before calling it safe; give each run its own output file name; check that no run is going before typing into a shared terminal.
- Measure a step the server can see instead of asking; word reply buttons by what the owner sees, never only "done".
- An answer that arrives as a failed shell command ("Q1 B"): act on the plain reading, say so, offer a one-click correction; record the later chat confirmation verbatim.
- Why: a "safe" verdict pointed at the wrong checkout; a second run's `tee` truncated the first run's file; a "done" button was clicked with the step not done.
