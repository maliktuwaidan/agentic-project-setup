# Hiccup audit (step 1 of `/retro`, lesson skill part 4)

Goal: fewer tokens, less time on next request. `agent-hiccups` reads transcripts with no model call; you review only lines it points to. Raw details stay on this server; inboxes get short entries only.

## 1. Find sessions

**Full pass (owner choice, decision 47):** every session owner still sees in AI tool, in every repo on this server. Archived sessions are left out: not audited, not deleted. Do not stop early or sample.

- **HIC-1.1** In: the start of `/retro`; archived mark is only in app. Do: your tool can list app's sessions (`TOOLS.md`, "session list"): get all in one call, archived included, no filter, limit above their number; then, same session, `agent-hiccups listed` (no file): takes newest list from this session's own transcript, valid 1 hour. Refuses a list that is filtered, as long as its limit, unreadable or old: list again. Only with no transcript or several pages: whole list unchanged, as JSON (at least `title`, `cwd`, `isArchived`, `lastActivityAt` per session), in scratch file, then `agent-hiccups listed --archived <file>`. No such list: go on; app sessions are left out, report says to run `/retro` from app. Check: count is app's own count.
- **HIC-1.2** In: HIC-1.1 done. Do: `agent-hiccups scan`, then `agent-hiccups pending`. Pending = not audited yet, or went on after its audit; flagged sessions first; one changed in last 10 minutes waits for next run. Check: each `left out` line and its reason is in report, never a guessed archived mark.
- **HIC-1.3** In: owner wants it smaller. Do: row below. Check: the report names limit used.

| For | Do |
|---|---|
| Good (owner edits it) | `env` in AI tool's settings: `AGENT_RETRO_SESSIONS` `10` (at most 10 per run, flagged first), `AGENT_RETRO_DAYS` `30` (changed in last 30 days). Unset or `all`: everything |
| This run, from owner's words ("retro 10", "retro, last 30 days", "retro this repo", "retro all") | `pending --limit 10`, `--days 30`, `--project .`, `--limit all --days all`; they win over setting |

- **HIC-1.4** In: over 5 sessions. Do: load `token-cost`, then read-only subagents, 1 to 3 sessions each (a long one alone), flagged first, in one message. Each writes per session confirmed findings with `file:line`, false alarms, missed hiccups to report file its brief names, returns at most ten lines. Main session reads those files by line range, merges causes, alone writes inboxes and runs `done`. Check: main session read evidence line of each finding.
- **HIC-1.5** In: before those subagents start. Do: save `agent-hiccups show <id> --around` of each session to scratch file. Check: one file per session.
- **HIC-1.6** In: the brief of each. Do: give its files, session ids, parts 2 and 3, and these lines: "Work from the saved file; open the transcript only by line range, never a whole timeline or a saved tool result in full. Cut every read of it to about 300 characters per record. Stop at 40 tool calls and report done and left. Do not check whether a cause is already fixed: the main session does that. Write your report to the file this brief names and return at most ten lines." Check: lines are in brief. Why: 2026-12-27, three agents without them read 5.3M tokens in 36 calls, up to 290k context; with them 144k to 184k tokens per agent. 2026-12-29, 11 reports of up to 60 lines pushed main context past 250k before apply step.

## 2. Each session

- **HIC-2.1** In: a pending session. Do: `agent-hiccups show <id> --around` (a unique start of id is enough), or read its saved file (HIC-1.5). Check: you have time (wall, active, first edit), calls, tokens, findings with `file:line`, and 3 cut records before and after each evidence line (`--around N`: at most 20).
- **HIC-2.2** In: those findings. Do: read that output, plus owner prompts; open transcript only for what it leaves out, by line range. Check: never a whole transcript.
- **HIC-2.3** In: each finding. Do: decide: real hiccup, or false alarm (intended work, such as planned retry). Check: line that shows it.
- **HIC-2.4** In: every session, also with no finding. Do: check review-only types (part 3). Check: each type looked at.
- **HIC-2.5** In: a hiccup no trigger caught. Do: a `detector-gap` entry (HIC-5.1). Check: it is in stack inbox.

## 3. Review-only types

Script triggers, thresholds, hit counts: `agent-hiccups triggers`. Also: call load gate refused (A15), calls with no verdict (A16), failure hidden in a good call (A17), call that waited 60 s or more before it started (A18: only calls with a `call-started` record, so not subagents' calls and not agent starts, whose waits are in gate's own log). "first edit" in `show` also counts a file written by shell command. These need judgment:

| ID | Hiccup | Look for |
|---|---|---|
| B4 | Lost constraint or redone step | a step done twice, an owner rule dropped after compaction |
| C4 | Blind strategy switch | an approach dropped with no stated reason |
| C9 | Kept going after done | calls or wake-ups after goal was met |
| C10 | False "done" | said done or passing, later found broken; a check skipped or assumed (CORE-9) |
| D4 | Owner rule broken | a stated owner or project rule not followed |
| D5 | Misread intent | built wrong thing |
| D6 | Scope overreach | changed more than asked |
| D7 | Asked what docs answer, or did not ask when unclear | |
| E2 | Agent result ignored | parent redid or ignored an agent's output |
| E3 | Says one thing, does another | action differs from stated plan, or from step IDs in footer |

## 4. Write entries

- **HIC-4.1** In: confirmed hiccups. Do: one entry per cause, merged across sessions, in format below (LES-2.1); already in inbox: `(seen again YYYY-MM-DD)`. Check: numbers come from `agent-hiccups`.

```
- YYYY-MM-DD | hiccup | <ID> <tool or area>
  What: <what happened, facts only>
  Cost: <time lost> s, <tokens> tokens, <n> sessions (agent-hiccups)
  Rule: <what to do next time, one sentence>
```

- **HIC-4.2** In: which inbox (LES-1.1; the trigger home G, P, GP is only hint). Do: **General**, a fix any project can reuse (kit, skill, hook, server config, `token-cost` step): stack inbox. **Specific**, fix is in repo session worked in: that repo's `docs/lessons/inbox.md`. Check: a General entry has no project, repo, path, host, customer or person name.
- **HIC-4.3** In: a Specific entry for another repo. Do: append it in temporary worktree of that repo, branch `chore/retro-lessons-<date>` from its default branch, commit only that file, land it like leftover (CLEAN-2.2), then `agent-clean branches <branch> --repo <path> --yes`. Promoted there, by its own `/retro`. Repo without `docs/lessons/`: one `TODO` line. Check: merged, or in `TODO`.

## 5. Detector health

- **HIC-5.1** In: a missed hiccup. Do: stack entry below. Promote it (kit PR) after seen twice, or once when severe: a rule and `TRIGGERS` row in `hiccup_rules.py`, fixture and check in `tests/hiccups-test.sh`, and row in part 3 if it stays review-only. Check: new test fails on old code.

```
- YYYY-MM-DD | detector-gap | agent-hiccups
  What: <hiccup type and how it shows in a transcript, no names>
  Rule: new trigger: <signal>, threshold <n>, home <G|P|GP>
```

- **HIC-5.2** In: a false alarm. Do: `agent-hiccups done <id> --fp <IDs>`. `triggers` marks NOISY (half or more of hits were false) and DEAD (no hit in 20+ sessions): propose a threshold (`AGENT_HICCUP_<ID>=<n>`, 0 turns it off) or kit PR. Check: `triggers` counts it.

## 6. Close

- **HIC-6.1** In: entries are written. Do: read them back in inbox. Check: each is there, before HIC-6.2, never the other way round.
- **HIC-6.2** In: sessions that were really reviewed. Do: `agent-hiccups done <id>...` for those only. Check: exit 0.
- **HIC-6.3** In: HIC-6.2 done. Do: `agent-hiccups pending` again, with same options. Check: with no limit it is empty; what is left goes in report with reason (over owner's limit, changed during run, agent refused by CPU gate, `left out` lines).
- **HIC-6.4** In: promoting (LES-4.3). Do: for `hiccup`, first rung is check, script or trigger that prevents or catches it, then a `token-cost` step (stack) or project rule, with its numbers. Processed entries move to `LOG.md`. Check: next scan shows fewer hits; none fewer: back to inbox with `(no drop YYYY-MM-DD)`.
- **HIC-6.5** In: the end. Do: one table, ranked by severity: Rank, Category (General or Specific), Severity, Mandatory, Why, Action, Time lost, Tokens. Check: one line above it: sessions audited, left, left out and why, limit used.
