---
name: lesson
description: "Capture a gotcha, correction, small decision or token cost hot spot as a lesson. Invoke with /lesson followed by the lesson text."
disable-model-invocation: true
---

# /lesson

Record one lesson now. It is promoted later by `/retro`. A step has ID, `In` (when), `Do`, `Check` (proof). Kit folder: `~/.agents/agent-stack/`.

## 1. Pick the inbox

- **LES-1.1** In: a lesson. Do: ask "where does the fix live?" and pick row. Check: a stack entry names no project, repo, path, host, customer or person (it goes to public kit repo).

| Kind | The fix is in | File |
|---|---|---|
| Project | this repo (its code, config, CI, hooks, data, product, brand, deploy), even when plugin, hook or AI tool caused it; a cost lesson fixed by repo script or project rule; not sure | `docs/lessons/inbox.md` in repo |
| Stack | kit (`bootstrap.sh`, `install.sh`, `lessons.sh`, `lesson` and `token-cost` skills, `lean-worker`, `agent-hiccups` triggers, an audit budget, `project-template`, `agent-project-init`), server-wide config (AI tool settings, plugin pins); not inside repo | `lessons-inbox.md` in kit folder |

## 2. Append one entry (never rewrite the file)

- **LES-2.1** In: inbox is picked. Do: append entry below, today's date, user's words for correction. Same lesson already there: add `(seen again YYYY-MM-DD)` to its `What:` line instead. Check: no secrets, tokens, customer or personal data in it.

```
- YYYY-MM-DD | <gotcha|decision|correction|false-positive|cost|hiccup|detector-gap> | <path, tool or area>
  What: <what happened, one sentence, facts only>
  Cost: <cost and hiccup entries: calls, context per call, tokens, time lost; source (agent-token-usage, agent-hiccups)>
  Rule: <what to do next time, one sentence>
```

- **LES-2.2** In: an agent over 40 calls or 150k context; same check run by hand a third time; many calls where one script or chained call would do; an `agent-token-usage` finding. Do: type `cost`; no numbers yet: `agent-token-usage --project .` first. Check: `Cost:` line has numbers and source.

## 3. Show it

- **LES-3.1** In: entry is written. Do: one footer line `Lesson: <Rule>`, with `stack` or `project` in brackets. Do not promote it now. Check: line is there.

## 4. Promote (in `/retro`, not now)

- **LES-4.1** In: `finishing-a-development-branch` done on gate-hit work, or `agent-lessons status` says run `/retro`. Do: offer `/retro`. In it read in order: hiccup audit (`hiccups.md` in this skill folder), this repo's `docs/lessons/inbox.md` and `LOG.md`, stack inbox, with session log. Check: each was read.
- **LES-4.2** In: a stack entry whose fix is in this repo, or that names this project. Do: ask approval, then (1) append it to this repo's `docs/lessons/inbox.md`, same format, `(moved from stack inbox YYYY-MM-DD)` added to its `What:` line, (2) check it is there, (3) remove it from stack inbox. Never remove first. Entries about another project or kit stay. Check: one copy, in repo.
- **LES-4.3** In: each entry. Do: pick first rung that fits, then ask for approval: 1. automated check (test, lint, `.opengrep/rules/`, hook, CI); 2. ADR (architecture); 3. `GLOSSARY.md` (a word); 4. `CODING_STANDARDS.md` (judgment, review time); 5. one pointer line in project's `AGENTS.md` (or its older rules file); 6. drop (one-off). A rule for kit follows kit's own `AGENTS.md`: any AI, step ID. Check: user said yes.
- **LES-4.4** In: a `cost` entry. Do: first rung a script or check (one command for repeated hand runs, a budget in `agent-token-audit`); next a step in `token-cost` skill (stack; `SKILL.md` under 5,000 tok, reason in `why.md`, tool gotchas and handover in `gotchas.md`) or project rule, with its numbers and date. Never drop one without numbers that show it is gone. Check: next `agent-token-usage` run shows drop; no drop: back to inbox with `(no drop YYYY-MM-DD)`.
- **LES-4.5** In: every `/retro`. Do: read newest weekly report (`agent-token-usage --last --project .`) and offer each finding as a `cost` entry. Report switched off (`agent-token-usage --status` prints "token report: off"): `agent-token-usage --days 7 --project .` instead. Check: cost part is in report, never skipped in silence.
- **LES-4.6** In: approved. Do: apply it, move entry to `docs/lessons/LOG.md` with "Promoted to". Stack lessons wait in their inbox for `agent-lessons stack-sync`. Code moved away from ADR: a new ADR replaces it. Check: row is in `LOG.md`, entry is gone from inbox.
- **LES-4.7** In: more than 5 approved rows, or rows in more than one repo. Do: one detached apply session per repo (reports to owner); each row agent lands its own PR, reports one line; session that ran retro applies nothing itself. Apply starts in fresh sessions or agents before retro passes 300k context, also when owner says "do all". Retro asks for apply go-ahead in same reply as its ranked table, starts apply sessions in owner's next turn (a turn a notice started may not be able to start session). Check: retro session has no apply commits. Why: 2026-12-20, one session applied 13 rows in 3 repos: 138 main calls, 122 over 150k, peak 451k, 40.5M main tokens; 2026-12-22, retro over 15 sessions applied its rows itself, reached 310k, context gate refused its last landing; 2026-12-29, apply sessions refused in a turn woken by agent notices: one extra owner turn at 265k context.
- **LES-4.9** In: an apply session, before its first edit or brief. Do: check what already covers each row: open pull requests and their branches first (`agent-forge pr list`), then merged ones; a brief that says "check the merged ones" names open ones too. Check: result names every open pull request. Why: 2026-12-29, check on merged work only missed an open pull request that held two rows: agent built both again (about 10 minutes lost), one stop, new step IDs numbered again.
- **LES-4.10** In: an apply session over more than 5 rows. Do: one read-only agent does check of LES-4.9, returns a table; write one shared brief plus three lines per agent; first plan names hand-over point (after first wave is started). Check: that point is in first plan. Why: 2026-12-29, session for 18 rows started at about 85k, did check and wrote eight briefs itself: about 45 main calls between 90k and 202k, and hand-over needed one more owner turn.
- **LES-4.8** In: every `/retro`, without asking. Do: `cleanup.md` in this skill folder. Part 1 deletes finished sessions once audit has written its entries, before any approval; the rest removes or lands branches they left, last. Check: its report table (CLEAN-4.1).
