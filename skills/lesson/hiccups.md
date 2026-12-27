# Hiccup audit (step 1 of `/retro`, lesson skill part 4)

Goal: fewer tokens and less time on the next request. `agent-hiccups` reads transcripts with no model call; you review only the lines it points to. Raw details stay on this server; inboxes get short entries only.

## 1. Find sessions

**Full pass (owner choice, decision 47):** every session the owner still sees in Claude Code, in every repo on this server. Archived sessions are left out: not audited, not deleted. Do not stop early or sample.

1. Desktop app: the archived mark is only in the app. When a session tool `list_sessions` can be loaded, call it with `include_archived: true` and a limit above the number of sessions (it returns the newest 20 by default; page through until the list is complete), write its JSON (at least `title`, `cwd`, `isArchived`, `lastActivityAt` per session, unchanged) to a scratch file, then `agent-hiccups listed --archived <file>` (`--archived`: `agent-clean sessions --orphans` needs it; valid 1 hour). No such tool: go on; Desktop sessions are left out, and the report says to run `/retro` from the Desktop app.
2. Then:

```
agent-hiccups scan
agent-hiccups pending
```

Pending = not audited yet, or went on after its audit. Sessions where a trigger fired come first. A session changed in the last 10 minutes waits for the next run. `left out` lines tell what is missing and why: put them in the report, never guess an archived mark.

The owner can make it smaller:

| For | Do |
|---|---|
| Good (owner edits it) | `env` in `~/.claude/settings.json`: `"AGENT_RETRO_SESSIONS": "10"` (at most 10 per run, flagged first), `"AGENT_RETRO_DAYS": "30"` (changed in the last 30 days). Unset or `all`: everything |
| This run, from the owner's words ("retro 10", "retro, last 30 days", "retro this repo", "retro all") | `pending --limit 10`, `--days 30`, `--project .`, `--limit all --days all`; they win over the setting |

Over 5 sessions: load `token-cost`, then read-only subagents with 1 to 3 sessions each (a long one alone), flagged ones first, sent in one message. First save `agent-hiccups show <id> --around` of each session to a scratch file. Each brief gives those files, parts 2 and 3, and these lines:

- work from the saved file; the transcript only by `offset`/`limit`, never a whole timeline, never a saved tool result in full
- cut every read of a transcript to about 300 characters per record
- stop at 40 tool calls and report done and left
- do not check whether a cause is already fixed: the main session does that

Why: 2026-12-27, three agents without these lines read 5.3M tokens in 36 calls, up to 290k context; with them 144k to 184k tokens per agent. Each agent returns per session: confirmed findings with `file:line`, false alarms, missed hiccups. The main session checks the evidence line of each finding, merges causes, and alone writes the inboxes and runs `done`.

## 2. Each session

1. `agent-hiccups show <id> --around` (a unique start of the id is enough): time (wall, active, first edit), calls, tokens, findings with `file:line` evidence, and 3 cut transcript records before and after each evidence line (`--around N`: at most 20; about 40 KB in all).
2. Read that output first, plus the owner prompts. Open the transcript only for what it leaves out, by `offset`/`limit`. Never read a whole transcript.
3. Each finding: real hiccup, or false alarm (intended work, such as a planned retry).
4. Check the review-only types (part 3), also in sessions with no finding.
5. A hiccup no trigger caught: `detector-gap` entry (part 5).

## 3. Review-only types

Script triggers, thresholds and hit counts: `agent-hiccups triggers`. These need judgment:

| ID | Hiccup | Look for |
|---|---|---|
| B4 | Lost constraint or redone step | a step done twice, an owner rule dropped after a compaction |
| C4 | Blind strategy switch | an approach dropped with no stated reason |
| C9 | Kept going after done | calls or wake-ups after the goal was met |
| C10 | False "done" | said done or passing, later found broken |
| D4 | Owner rule broken | a stated owner or project rule not followed |
| D5 | Misread intent | built the wrong thing |
| D6 | Scope overreach | changed more than asked |
| D7 | Asked what the docs answer, or did not ask when unclear | |
| E2 | Agent result ignored | parent redid or ignored an agent's output |
| E3 | Says one thing, does another | action differs from the stated plan |

## 4. Write entries

One entry per cause, merged across sessions; already in the inbox: `(seen again YYYY-MM-DD)`. Format: lesson skill part 2, type `hiccup`:

```
- YYYY-MM-DD | hiccup | <ID> <tool or area>
  What: <what happened, facts only>
  Cost: <time lost> s, <tokens> tokens, <n> sessions (agent-hiccups)
  Rule: <what to do next time, one sentence>
```

The fix decides the inbox (lesson skill part 1). The trigger home (G, P, GP) is only a hint.
- **General**: a fix any project can reuse (kit, skill, hook, server config, `token-cost` row). Stack inbox. No project, repo, path, host, customer or person name.
- **Specific**: the fix is in the repo the session worked in. That repo's `docs/lessons/inbox.md`. Another repo than this one: append it in a temporary worktree of that repo, branch `chore/retro-lessons-<date>` from its default branch, commit only that file, and land it like a leftover (`cleanup.md` part 2), then `agent-clean branches <branch> --repo <path> --yes`. It is promoted there, by its own `/retro`. Repo without `docs/lessons/`: one `TODO` line.

## 5. Detector health

- Missed hiccup, stack inbox:

```
- YYYY-MM-DD | detector-gap | agent-hiccups
  What: <hiccup type and how it shows in a transcript, no names>
  Rule: new trigger: <signal>, threshold <n>, home <G|P|GP>
```

  Promote it (kit PR) after it is seen twice, or once when severe: a rule and `TRIGGERS` row in `hiccup_rules.py`, a fixture and check in `tests/hiccups-test.sh`, and a row in part 3 if it stays review-only.
- False alarm: `agent-hiccups done <id> --fp <IDs>`. `triggers` marks NOISY (half or more of the hits were false) and DEAD (no hit in 20+ sessions): propose a threshold (`AGENT_HICCUP_<ID>=<n>`, 0 turns it off) or a kit PR.

## 6. Close

1. Entries written and checked first, then `agent-hiccups done <id>...`. Never the other way round. Mark only sessions that were really reviewed.
2. Validate the pass: `agent-hiccups pending` again, with the same options. With no limit it must be empty. What is left goes in the report with the reason (over the owner's limit, changed during the run, agent refused by the CPU gate, `left out` lines).
3. Promote (lesson skill part 4). For `hiccup`, the first rung is a check, script or trigger that prevents or catches it, then a `token-cost` row (stack) or a project rule, with its numbers. After promotion the next scan must show fewer hits; none fewer: back to the inbox with `(no drop YYYY-MM-DD)`.
4. Processed entries move to `LOG.md`: the inbox is emptied, the history is kept.
5. Report one table, ranked by severity: Rank, Category (General or Specific), Severity, Mandatory, Why, Action, Time lost, Tokens. Above it one line: sessions audited, left, left out and why, and the limit used.
