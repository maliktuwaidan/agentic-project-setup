---
name: token-cost
description: "Token cost and agent-work rules. Load before planning a multi-step task, before any subagent call (size, brief, resume, fix round, worktrees), before proposing or starting a session, and before a ship, a full gate, a check you have run by hand before or a command handed to the owner."
---

# Token cost

Every model call reads whole context again. Cost = calls x context per call: cut calls, keep each context small.
These steps beat a plugin skill's advice on agent size, briefs, resume, parallel runs. Step = ID, `In` (when), `Do`, `Check` (proof). Measured reason per ID: `why.md`, read only to judge an exception.

## 1. Plan for cost before acting

- **TOK-1.1** In: a multi-step task. Do: name in plan phases, one agent per phase, and checks; pick path with fewer calls for same result. Check: the plan has all three.
- **TOK-1.2** In: a new feature or ship. Do: a fresh session that reads only plan or state file, never a whole handover. Design gate over 100k: DETAIL-2.5. Check: first context 75k to 90k.
- **TOK-1.3** In: a ship, context over 150k. Do: fresh session first, or hand ship to one agent. Check: who gives word for merge: TOK-3.8.
- **TOK-1.4** In: several ships ahead, or same check in several repos. Do: one agent for all, or chain checks in one background call that reports once: each agent result or notice is one read of parent's context. Check: one notice.
- **TOK-1.5** In: over 200k a request is wrapped up or new work comes next; or release or `/retro` comes next. Do: MAIN-7.3, before next request and before asking its go-ahead, never after. Check: offered.
- **TOK-1.6** In: a line from `agent-context-nudge`: reminder over 200k, one per 50k step, detach line at session start. Do: act on it: hand the rest to a fresh agent with done-and-left note; detach. Reminder over 200k with more than one step left: write state file in that turn, hand over before next edit (at 250k edit gate refuses, hand-over then costs one more session). Check: done in that turn. `AGENT_CONTEXT_NUDGE`, 0 = off.
- **TOK-1.7** In: main session over 250k. Do: hand off to fresh session: gate refuses new agents, workflows, `agent-forge pr land`, and edits except on notes (state, plan, brief ...), memory, lesson and temp files. Review agent passes: agent type with a word starting `review`, or description that starts with "Review" or "Re-review", never a fork. Check: hand-off note exists. `AGENT_CONTEXT_GATE`, 0 = off.
- **TOK-1.8** In: over 600k one prompt per session is blocked, and one after each compaction. Do: owner starts fresh or resends. Check: none needed. `AGENT_CONTEXT_BLOCK`, 0 = off.
- **TOK-1.9** In: over 200k, a question whose answer can start build or release work. Do: first option "in a fresh session". Check: it is in question.
- **TOK-1.10** In: over about 100 KB of source to read before first question or edit, or to cut a plan. Do: one read-only agent returns facts (for a plan: parts, with files and lines). Check: main session keeps only its summary.
- **TOK-1.11** In: tools whose schemas load on demand. Do: load only what next step needs, in one call with exact names; a browser look goes to subagent. Check: one load call.

## 2. Subagents: parallel, size, brief, resume

- **TOK-2.1** In: steps that share no file and need no result from each other. Do: subagents in one message: search, research, review, tests, code edits (owner rule, decision 44). Beats superpowers' "never dispatch multiple implementation subagents in parallel"; its per-task review stays. Check: plan marks each task with tasks it waits for.
- **TOK-2.2** In: steps on same file, schema, migration or lockfile; a step that needs another's result; integration; ships. Do: in order, one branch at a time. Single read or command: batched call, not an agent. Check: no two at once.
- **TOK-2.3** In: parallel writers. Do: one worktree per agent from plan branch; not possible: in order. Brief names each agent's own dev server port, test database, demo users, worktree, and the only files it may edit. Shared fixture or text change is done once, before. Check: no value is in two briefs.
- **TOK-2.4** In: agents in worktrees. Do: parent creates all worktrees and one scratch subfolder per agent in one command before sending agents; each dispatch text names its agent's two paths, says they exist. Before a worker starts, check its worktree root is a folder it may edit (else each edit asks permission). Probe files only inside own worktree, no `git stash` (a WIP commit). A hook check wired in a worktree runs main checkout's hook script: run a new check by hand once. Commit controller edits before a reviewer starts on same checkout, or say what is staged. Check: `git status --short` in that worktree before integrating.
- **TOK-2.5** In: a start takes long, or is held by CPU gate (over 60% CPU everything waits; low memory refuses agents and workflows at once). Do: wait; held after 10 minutes: send same call again; refused for memory: small task yourself, else send call again later; never drop the task; own background work still running: end turn, its notice wakes you. Never stop a process you did not start. Check: `agent-cpu-gate status` (never held; nor are `ps`, `free`, `kill`).
- **TOK-2.6** In: sizing an agent. Do: one deliverable, about 40 tool calls or 150k context at most, about 4 files (or one page or component); larger: split before dispatch. Builder brief holds about 15 edits, says "first commit by call 20"; deliberate test breaks (at most 4) get own agent. Browser look gets own agent, or is planned before call 25. Every brief says "stop at 40 tool calls, even mid-task, and report done and left". Check: `agent-call-cap` refuses calls after the 40th except hand-back, one write of report file (`.md` or `.txt`) and one pure commit, says at 25 and 32 how many files are uncommitted (`AGENT_CALL_CAP`, 0 = off).
- **TOK-2.7** In: an agent stopped at cap. Do: a fresh agent continues from its done, left and uncommitted report (GOT-6.2). The count spans resumes: resume only one well under 40 calls. Check: new brief holds that report.
- **TOK-2.8** In: a brief with several phases (build, figures, docs, translations). Do: one agent per phase, each given previous summary. Hook or guard change: one agent for code and tests, then review, then one small agent for every rule and doc line that states the behaviour. Check: one phase per brief.
- **TOK-2.9** In: writing a brief. Do: begin with `Goal:` and `Part:` lines (DETAIL-1.3), name files with line ranges (`graphify def|callers`, `grep -n`), acceptance check, plan path (never plan text), and copy in WORK-1, 2, 3 and 8 of `lean-worker` (`agents/lean-worker.md` in kit folder). Ask for step IDs skipped. Check: goal, files, lines, check and 40-call line are in it.
- **TOK-2.10** In: a long check (gate, full test run). Do: `set -o pipefail; <cmd> 2>&1 | tee <file>`, wait for completion notice, read result line; never poll. Foreground command over about 180 s can move to background. Wrapper that forks its run can notify early: wait for an end marker it writes to log. Check: passed-tests count, not exit 0 alone.
- **TOK-2.11** In: notices that wake parent. Do: builder brief says "run your own checks in one wait call and report once", never end a turn on "waiting". Child session asks owner at its own turn end, never through parent. Parent answers an interim notice in one line, no tool call; a turn that only starts an agent or takes in its report also ends with one line, the `Waiting on` of REPLY-8: no recap call, no other footer. Never start an agent only to wait for a job: lead starts long job in background, ends its turn, goes on at notice. Reviewer starts only after builder's hand-back. Check: one report per agent.
- **TOK-2.12** In: picking agent. Do: read-only search: read-only search agent. Edit or doc work with no MCP tool, skill or subagent: `lean-worker`, model and effort in the call; its brief needs only task, files with lines, check. Else general agent. Check: `lean-worker` has a turn limit as backstop: stopped there it sends no report, so ask for done and left.
- **TOK-2.13** In: a fix round. Do: resume implementer only if it ended under 150k; else a fresh agent gets finding with files and lines. Check: its last context size.
- **TOK-2.14** In: a reviewer's cannot-verify item. Do: a failing-first test in fix round, never by reading code; implementer stops if that test passes. Check: the test failed first.
- **TOK-2.15** In: a bug report. Do: a subagent reproduces it first (test, script, or real browser for UI), with test data. Main session does not debug by reading code and logs. Check: a failing repro.
- **TOK-2.16** In: several agents or sessions at work. Do: each writes its result to its own file, named in dispatch text itself; parent merges them into state file and reports once per phase. Shared notes file has one writer, the others send it their lines. Check: no path to write to stands in two dispatch texts.
- **TOK-2.17** In: a parent hands over to another session. Do: only when no agent runs, or name new session as reader of those files; name each running job (build, review, land) and its one owner; open questions move too. Start next session before closing message, which links it, asks nothing; start times out: write brief file, try once more, then give owner one sentence to type. Check: no job has two owners; old parent asks and relays nothing after it.
- **TOK-2.18** In: the first brief of a change that gets a review. Do: name wanted result for each bad case, not a list of dangers: action done twice, done late, sent from old page, with empty or broken value, while other service refuses, after logout or Back button. Check: each case that applies has its result.
- **TOK-2.19** In: reviewer blocks same mechanism a second time. Do: change design before next fix (list what is safe, not what is dangerous). Check: the fix brief names new design.
- **TOK-2.20** In: a change that reviewer agent reads. Do: main session reads `git diff --stat` and findings, never full diff; a finding in doubt: only its lines. Check: no full diff in main context.
- **TOK-2.21** In: before proposing or starting a session, or a review after hand-over. Do: look for same item in running sessions (session list, `TOOLS.md` part 1), worktree list, fetched default branch, open pull requests with their review comments. Another running session has it: message that one, start nothing. It landed, or this head has its review: drop item. Check: proposal or brief names what was looked at.

## 3. Checks, ships and repeated runs

- **TOK-3.1** In: before a full gate. Do: touched toolchain's fast checks (lint, touched app's tests), ask "what re-breaks this", run review and apply findings, then one gate run on final tree, every planned piece joined; never gate beside review. Check: its FAIL/WARN lines and summary.
- **TOK-3.2** In: pushed, PR open, review that plan or owner rules set has passed (owner's "release it" never replaces it). Do: `agent-forge pr land N`: one call, waits for checks and merges. Never checks, waits, merge as separate calls. Not set up here: `gh pr checks N --watch --fail-fast && gh pr merge N`, tell owner `agent-repo-access setup` is missing; never chain it after land. Check: merged; run only cleanup it lists (refused or failed: GOT-6.60).
- **TOK-3.3** In: waiting for land or CI. Do: main session sends it in background and waits for notice (`agent-wait-guard` denies polling loops, `tail --pid`, `tail -f`; `AGENT_WAIT_GUARD=0` off); 170 s wait calls are for subagents only. Check: no poll call.
- **TOK-3.4** In: a heavy run (full suite, gate). Do: start it with `agent-cpu-gate run -- <cmd>`, a full suite never bare: one machine-wide queue (`AGENT_HEAVY_WAIT`, 3600 s, then exit 75). Integrate one branch at a time; start no agent's gate while integration runs. Check: command's exit code.
- **TOK-3.5** In: announcing a ship. Do: only after main checkout's own gate: a worktree's gate used its own database. Check: that gate is green.
- **TOK-3.6** In: a multi-repo release on server that also runs CI. Do: every repo's local preflight before first default-branch push, or wait for pushed pipelines' test jobs. After red release: check load before re-run. Check: `agent-cpu-gate status`.
- **TOK-3.7** In: same check run by hand a third time. Do: one script for it (repo `scripts/`, or `~/.local/bin` for server checks) and a `cost` lesson. Check: script exists.
- **TOK-3.8** In: a merge, and whose word it needs. Do: `.merge.policy` written as `auto` in `.agent-stack.json` on default branch is owner's standing word, also where a merge ships: land on green, do not ask. Ask first when no policy is written or it is `ask`, this repo is not set up, owner said wait or stop, or PR changes `.merge` or `.auto`, or deletes or rewrites stored data. `/retro` clean up (CLEAN-2.2) and auto build (AUTO-4.2) keep own steps. Check: reviews of TOK-3.2, 4.2 and 4.3 are done; reply names what merged and what it shipped.

## 4. Not a cost

- **TOK-4.1** In: saving tokens. Do: never cut a review, skip a check or wrap test output for it. Check: reviews and checks ran.
- **TOK-4.2** In: security-trigger work (MAIN-3.1). Do: `differential-review` before merge, never deferred. Check: its result is on PR.
- **TOK-4.3** In: a hook, guard or settings-wiring change. Do: a review on its PR before land. Check: `agent-forge pr land` warns on PR with none.

## 5. Measure and learn

- **TOK-5.1** In: where did tokens go. Do: `agent-token-usage` (last 7 days; `--project <path>`, `--days N`, `--json`, `--lessons` for draft entries); one session: `--session ID`, never a hand sum of transcript records. Check: its numbers.
- **TOK-5.2** In: a step cost far more than it should. Do: a `cost` lesson (LES-2.2). Check: numbers in it.
- **TOK-5.3** In: a cost rule or script was promoted. Do: run `agent-token-usage` again; no drop: rework or drop rule. Check: drop.

## 6. Tool and shell gotchas, 7. Handover to the owner

- **TOK-6.1** In: before brief for web research, shape or visual work; an agent that edits files, runs shell chains or removes a worktree; several agents with same input; a change to hook or Bash guard; SQL on unknown table; a copy check after deploy; a repo step, owner step or ship while other sessions work on repo; naming why a subagent sent no report; anything handed to owner; a background chain whose exit code you will read; a commit for public repo; sibling agents that slow down together; cleaning a build or deploy tree; a refused clean-up before session ends; a build handed to child session; resuming after wait. Do: `grep -n '^## \|^- ' gotchas.md` beside this file, read lines you need. For app tools, a goal, headless runs, auto-reviewed commands and hosted pages: `TOOLS.md` part 2. Check: the step IDs are in brief.
- **TOK-6.2** In: after compaction. Do: load this skill again before next subagent or ship. Check: loaded.
