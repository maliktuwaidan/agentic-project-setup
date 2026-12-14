# Hiccup audit (step 1 of `/retro`, lesson skill part 4)

Goal: fewer tokens and less time on the next request. `agent-hiccups` reads transcripts with no model call; you review only the lines it points to. Raw details stay on this server; inboxes get short entries only.

## 1. Find sessions

```
agent-hiccups scan --project .
agent-hiccups pending --project .
```

Pending = not audited yet. Sessions where a trigger fired come first, then the others: every session is audited once. A session changed in the last 10 minutes waits for the next run. Audit at most 5 sessions per `/retro`; the rest stay pending.

## 2. Each session

1. `agent-hiccups show <id>`: time (wall, active, first edit), calls, tokens, findings with `file:line` evidence.
2. Read only the listed lines, by `offset`/`limit` (about 20 lines around each), plus the owner prompts. Never read a whole transcript.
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
- **Specific**: the fix is in this repo. `docs/lessons/inbox.md`.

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

1. Entries written and checked first, then `agent-hiccups done <id>...`. Never the other way round.
2. Promote (lesson skill part 4). For `hiccup`, the first rung is a check, script or trigger that prevents or catches it, then a `token-cost` row (stack) or a project rule, with its numbers. After promotion the next scan must show fewer hits; none fewer: back to the inbox with `(no drop YYYY-MM-DD)`.
3. Processed entries move to `LOG.md`: the inbox is emptied, the history is kept.
4. Report one table, ranked by severity: Rank, Category (General or Specific), Severity, Mandatory, Why, Action, Time lost, Tokens.
