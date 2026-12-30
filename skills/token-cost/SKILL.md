---
name: token-cost
description: "Token cost and agent-work rules. Load before planning a multi-step task, before any subagent call (size, brief, resume, fix round, worktrees), before proposing or starting a session, and before a ship, a full gate, a check you have run by hand before or a command handed to the owner."
---

# Token cost

Every model call reads the whole context again. Cost = calls x context per call. Cut the calls, keep each context small.
These steps beat a plugin skill's advice on agent size, briefs, resume and parallel runs. Each has an ID, `In` (when), `Do`, `Check` (proof). The measured reason for a step is in `why.md` under its ID: read it only to judge an exception.

## 1. Plan for cost before acting

- **TOK-1.1** In: a multi-step task. Do: name in the plan the phases, one agent per phase, and the checks; pick the path with fewer calls for the same result. Check: the plan has all three.
- **TOK-1.2** In: a new feature or ship. Do: a fresh session that reads only the plan or state file, never a whole handover. Design gate over 100k: DETAIL-2.5. Check: first context 75k to 90k.
- **TOK-1.3** In: a ship, context over 150k. Do: fresh session first, or hand the ship to one agent. Check: the owner's word per merge still applies, except in the `/retro` clean up and an auto build (AUTO-4.2).
- **TOK-1.4** In: several ships ahead, or the same check in several repos. Do: one agent for all of them, or chain the checks in one background call that reports once. Each agent result or notice is one read of the parent's context. Check: one notice.
- **TOK-1.5** In: over 200k a request is wrapped up or new work comes next; or a release or `/retro` comes next. Do: MAIN-7.3, before the next request and before asking its go-ahead, never after. Check: offered.
- **TOK-1.6** In: a line from `agent-context-nudge`: a reminder over 200k, one per 50k step, a detach line at a session start. Do: act on it: hand the rest to a fresh agent with a done-and-left note; detach. A reminder over 200k with more than one step left: write the state file in that turn and hand over before the next edit (at 250k the edit gate refuses, and the hand-over then costs one more session). Check: done in that turn. `AGENT_CONTEXT_NUDGE`, 0 = off.
- **TOK-1.7** In: main session over 250k. Do: hand off to a fresh session: the gate refuses new agents, workflows, `agent-forge pr land`, and edits except on notes (state, plan, brief ...), memory, lesson and temp files. A review agent passes: an agent type with a word starting `review`, or a description that starts with "Review" or "Re-review", never a fork. Check: the hand-off note exists. `AGENT_CONTEXT_GATE`, 0 = off.
- **TOK-1.8** In: over 600k one prompt per session is blocked, and one after each compaction. Do: the owner starts fresh or resends. Check: none needed. `AGENT_CONTEXT_BLOCK`, 0 = off.
- **TOK-1.9** In: over 200k, a question whose answer can start build or release work. Do: first option "in a fresh session". Check: it is in the question.
- **TOK-1.10** In: over about 100 KB of source to read before the first question or edit. Do: one read-only agent returns the facts. Check: the main session keeps only its summary.
- **TOK-1.11** In: tools whose schemas load on demand. Do: load only what the next step needs, in one call with exact names; a browser look goes to a subagent. Check: one load call.

## 2. Subagents: parallel, size, brief, resume

- **TOK-2.1** In: steps that share no file and need no result from each other. Do: subagents in one message: search, research, review, tests and code edits (owner rule, decision 44). Beats superpowers' "never dispatch multiple implementation subagents in parallel"; its per-task review stays. Check: the plan marks each task with the tasks it waits for.
- **TOK-2.2** In: steps on the same file, schema, migration or lockfile; a step that needs another's result; integration; ships. Do: in order, one branch at a time. A single read or command is a batched call, not an agent. Check: no two at once.
- **TOK-2.3** In: parallel writers. Do: one worktree per agent from the plan branch; not possible: in order. The brief names each agent's own dev server port, test database, demo users, worktree, and the only files it may edit. A shared fixture or text change is done once, before. Check: no value is in two briefs.
- **TOK-2.4** In: agents in worktrees. Do: the parent creates all worktrees and one scratch subfolder per agent in one command before it sends the agents; each dispatch text names its agent's two paths and says they exist. Before a worker starts, check that its worktree root is a folder it may edit (else each edit asks permission). Probe files only inside the own worktree, no `git stash` (a WIP commit). A hook check wired in a worktree runs the main checkout's hook script: run a new check by hand once. Commit controller edits before a reviewer starts on the same checkout, or say what is staged. Check: `git status --short` in that worktree before integrating.
- **TOK-2.5** In: a start takes long, or is held by the CPU gate (over 60% CPU everything waits; low memory refuses agents and workflows at once). Do: wait; held after 10 minutes: send the same call again; refused for memory: do a small task yourself, else send the call again later; never drop the task; own background work still running: end the turn, its notice wakes you. Never stop a process you did not start. Check: `agent-cpu-gate status` (never held; nor are `ps`, `free`, `kill`).
- **TOK-2.6** In: sizing an agent. Do: one deliverable, about 40 tool calls or 150k context at most, about 4 files (or one page or component); larger: split it before dispatch. A browser look gets its own agent, or is planned before call 25. Every brief says "stop at 40 tool calls, even mid-task, and report done and left". Check: `agent-call-cap` refuses calls after the 40th except the hand-back, one write of a report file (`.md` or `.txt`) and one pure commit, and says at 25 and 32 how many files are uncommitted (`AGENT_CALL_CAP`, 0 = off).
- **TOK-2.7** In: an agent stopped at the cap. Do: a fresh agent continues from its done, left and uncommitted report (GOT-6.2). The count spans resumes: resume only one well under 40 calls. Check: the new brief holds that report.
- **TOK-2.8** In: a brief with several phases (build, figures, docs, translations). Do: one agent per phase, each given the previous summary. A hook or guard change: one agent for code and tests, then the review, then one small agent for every rule and doc line that states the behaviour. Check: one phase per brief.
- **TOK-2.9** In: writing a brief. Do: begin with the `Goal:` and `Part:` lines (DETAIL-1.3), name the files with line ranges (`graphify def|callers`, `grep -n`), the acceptance check, the plan path (never the plan text), and copy in WORK-1, 2, 3 and 8 of `lean-worker` (`agents/lean-worker.md` in the kit folder). Ask for the step IDs skipped. Check: goal, files, lines, check and the 40-call line are in it.
- **TOK-2.10** In: a long check (gate, full test run). Do: `set -o pipefail; <cmd> 2>&1 | tee <file>`, wait for the completion notice, read the result line; never poll. A foreground command over about 180 s can move to the background. A wrapper that forks its run can notify early: wait for an end marker it writes to the log. Check: a passed-tests count, not exit 0 alone.
- **TOK-2.11** In: notices that wake the parent. Do: a builder brief says "run your own checks in one wait call and report once", never end a turn on "waiting". A child session asks the owner at its own turn end, never through the parent. The parent answers an interim notice in one line, no tool call. Never start an agent only to wait for a job: the lead starts the long job in the background, ends its turn and goes on at the notice. A reviewer starts only after the builder's hand-back. Check: one report per agent.
- **TOK-2.12** In: picking the agent. Do: read-only search: the read-only search agent. Edit or doc work with no MCP tool, skill or subagent: `lean-worker`, with model and effort in the call; its brief needs only the task, files with lines and the check. Else the general agent. Check: `lean-worker` has a turn limit as a backstop: stopped there it sends no report, so ask for done and left.
- **TOK-2.13** In: a fix round. Do: resume the implementer only if it ended under 150k; else a fresh agent gets the finding with files and lines. Check: its last context size.
- **TOK-2.14** In: a reviewer's cannot-verify item. Do: a failing-first test in the fix round, never by reading code; the implementer stops if that test passes. Check: the test failed first.
- **TOK-2.15** In: a bug report. Do: a subagent reproduces it first (test, script, or a real browser for UI), with test data. The main session does not debug by reading code and logs. Check: a failing repro.
- **TOK-2.16** In: several agents or sessions at work. Do: each writes its result to its own file, named in the dispatch text itself; the parent merges them into the state file and reports once per phase. A shared notes file has one writer, the others send it their lines. Check: no path to write to stands in two dispatch texts.
- **TOK-2.17** In: a parent hands over to another session. Do: hand over only when no agent runs, or name the new session as the reader of those files; name each running job (build, review, land) and its one owner. Check: no job has two owners, and the old parent relays nothing after it.
- **TOK-2.18** In: the first brief of a change that gets a review. Do: name the wanted result for each bad case, not a list of dangers: the action done twice, done late, sent from an old page, with an empty or broken value, while the other service refuses, after logout or the Back button. Check: each case that applies has its result.
- **TOK-2.19** In: the reviewer blocks the same mechanism a second time. Do: change the design before the next fix (list what is safe, not what is dangerous). Check: the fix brief names the new design.
- **TOK-2.20** In: a change that a reviewer agent reads. Do: the main session reads `git diff --stat` and the findings, never the full diff; a finding in doubt: only its lines. Check: no full diff in the main context.
- **TOK-2.21** In: before proposing or starting a session, or a review after a hand-over. Do: look for the same item in the running sessions (session list, `TOOLS.md` part 1), the worktree list, the fetched default branch and the open pull requests with their review comments. Another running session has it: message that one, start nothing. It landed, or this head has its review: drop the item. Check: the proposal or brief names what was looked at.

## 3. Checks, ships and repeated runs

- **TOK-3.1** In: before a full gate. Do: the touched toolchain's fast checks (lint, the touched app's tests), ask "what re-breaks this", run the review and apply its findings, then one gate run on the final tree, with every planned piece joined; never the gate beside the review. Check: its FAIL/WARN lines and summary.
- **TOK-3.2** In: pushed, PR open, the review the plan or owner rules set has passed (an owner's "release it" never replaces it). Do: `agent-forge pr land N`: one call that waits for checks and merges. Never checks, waits and merge as separate calls. Not set up here: `gh pr checks N --watch --fail-fast && gh pr merge N`, and tell the owner `agent-repo-access setup` is missing; never chain it after land. Check: merged; run only the cleanup it lists (refused or failed: GOT-6.60).
- **TOK-3.3** In: waiting for land or CI. Do: the main session sends it in the background and waits for the notice (`agent-wait-guard` denies polling loops, `tail --pid`, `tail -f`; `AGENT_WAIT_GUARD=0` off); the 170 s wait calls are for subagents only. Check: no poll call.
- **TOK-3.4** In: a heavy run (full suite, gate). Do: start it with `agent-cpu-gate run -- <cmd>`, a full suite never bare: one machine-wide queue (`AGENT_HEAVY_WAIT`, 3600 s, then exit 75). Integrate one branch at a time; start no agent's gate while an integration runs. Check: the command's exit code.
- **TOK-3.5** In: announcing a ship. Do: only after the main checkout's own gate: a worktree's gate used its own database. Check: that gate is green.
- **TOK-3.6** In: a multi-repo release on a server that also runs CI. Do: every repo's local preflight before the first default-branch push, or wait for the pushed pipelines' test jobs. After a red release: check load before a re-run. Check: `agent-cpu-gate status`.
- **TOK-3.7** In: the same check run by hand a third time. Do: one script for it (repo `scripts/`, or `~/.local/bin` for server checks) and a `cost` lesson. Check: the script exists.

## 4. Not a cost

- **TOK-4.1** In: saving tokens. Do: never cut a review, skip a check or wrap test output for it. Check: reviews and checks ran.
- **TOK-4.2** In: security-trigger work (MAIN-3.1). Do: `differential-review` before the merge, never deferred. Check: its result is on the PR.
- **TOK-4.3** In: a hook, guard or settings-wiring change. Do: a review on its PR before land. Check: `agent-forge pr land` warns on a PR with none.

## 5. Measure and learn

- **TOK-5.1** In: where did the tokens go. Do: `agent-token-usage` (last 7 days; `--project <path>`, `--days N`, `--json`, `--lessons` for draft entries); one session: `--session ID`, never a hand sum of transcript records. Check: its numbers.
- **TOK-5.2** In: a step cost far more than it should. Do: a `cost` lesson (LES-2.2). Check: numbers in it.
- **TOK-5.3** In: a cost rule or script was promoted. Do: run `agent-token-usage` again; no drop: rework or drop the rule. Check: the drop.

## 6. Tool and shell gotchas, 7. Handover to the owner

- **TOK-6.1** In: before a brief for web research, shape or visual work; an agent that edits files, runs shell chains or removes a worktree; several agents with the same input; a change to a hook or Bash guard; SQL on an unknown table; a copy check after a deploy; a repo step, owner step or ship while other sessions work on the repo; naming why a subagent sent no report; anything handed to the owner; a background chain whose exit code you will read; a commit for a public repo; sibling agents that slow down together; cleaning a build or deploy tree; a refused clean-up before a session ends; a build handed to a child session; resuming after a wait. Do: `grep -n '^## \|^- ' gotchas.md` beside this file, read the lines you need. For app tools, a goal, headless runs, auto-reviewed commands and hosted pages: `TOOLS.md` part 2. Check: the step IDs are in the brief.
- **TOK-6.2** In: after a compaction. Do: load this skill again before the next subagent or ship. Check: loaded.
