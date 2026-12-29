---
name: lesson
description: "Capture a gotcha, correction, small decision or token cost hot spot as a lesson. Invoke with /lesson followed by the lesson text."
disable-model-invocation: true
---

# /lesson

Record one lesson now. It is promoted later by `/retro`. A step has an ID, `In` (when), `Do`, `Check` (proof). Kit folder: `~/.agents/agent-stack/`.

## 1. Pick the inbox

- **LES-1.1** In: a lesson. Do: ask "where does the fix live?" and pick the row. Check: a stack entry names no project, repo, path, host, customer or person (it goes to the public kit repo).

| Kind | The fix is in | File |
|---|---|---|
| Project | this repo (its code, config, CI, hooks, data, product, brand, deploy), even when a plugin, hook or the AI tool caused it; a cost lesson fixed by a repo script or project rule; not sure | `docs/lessons/inbox.md` in the repo |
| Stack | the kit (`bootstrap.sh`, `install.sh`, `lessons.sh`, the `lesson` and `token-cost` skills, `lean-worker`, `agent-hiccups` triggers, an audit budget, `project-template`, `agent-project-init`), server-wide config (AI tool settings, plugin pins); not inside a repo | `lessons-inbox.md` in the kit folder |

## 2. Append one entry (never rewrite the file)

- **LES-2.1** In: the inbox is picked. Do: append the entry below, today's date, the user's words for a correction. Same lesson already there: add `(seen again YYYY-MM-DD)` to its `What:` line instead. Check: no secrets, tokens, customer or personal data in it.

```
- YYYY-MM-DD | <gotcha|decision|correction|false-positive|cost|hiccup|detector-gap> | <path, tool or area>
  What: <what happened, one sentence, facts only>
  Cost: <cost and hiccup entries: calls, context per call, tokens, time lost; source (agent-token-usage, agent-hiccups)>
  Rule: <what to do next time, one sentence>
```

- **LES-2.2** In: an agent over 40 calls or 150k context; the same check run by hand a third time; many calls where one script or chained call would do; an `agent-token-usage` finding. Do: type `cost`; no numbers yet: `agent-token-usage --project .` first. Check: the `Cost:` line has numbers and their source.

## 3. Show it

- **LES-3.1** In: the entry is written. Do: one footer line `Lesson: <Rule>`, with `stack` or `project` in brackets. Do not promote it now. Check: the line is there.

## 4. Promote (in `/retro`, not now)

- **LES-4.1** In: `finishing-a-development-branch` done on gate-hit work, or `agent-lessons status` says run `/retro`. Do: offer `/retro`. In it, read in this order: the hiccup audit (`hiccups.md` in this skill folder), this repo's `docs/lessons/inbox.md` and `LOG.md`, the stack inbox, with the session log. Check: each was read.
- **LES-4.2** In: a stack entry whose fix is in this repo, or that names this project. Do: ask approval, then (1) append it to this repo's `docs/lessons/inbox.md`, same format, `(moved from stack inbox YYYY-MM-DD)` added to its `What:` line, (2) check it is there, (3) remove it from the stack inbox. Never remove first. Entries about another project or the kit stay. Check: one copy, in the repo.
- **LES-4.3** In: each entry. Do: pick the first rung that fits, then ask for approval: 1. automated check (test, lint, `.opengrep/rules/`, hook, CI); 2. ADR (architecture); 3. `GLOSSARY.md` (a word); 4. `CODING_STANDARDS.md` (judgment, review time); 5. one pointer line in the project's `AGENTS.md` (or its older rules file); 6. drop (one-off). A rule for the kit follows the kit's own `AGENTS.md`: any AI, step ID. Check: the user said yes.
- **LES-4.4** In: a `cost` entry. Do: first rung a script or check (one command for repeated hand runs, a budget in `agent-token-audit`); next a step in the `token-cost` skill (stack; `SKILL.md` under 4,500 tok, its reason in `why.md`, tool gotchas and handover in `gotchas.md`) or a project rule, with its numbers and date. Never drop one without numbers that show it is gone. Check: the next `agent-token-usage` run shows the drop; no drop: back to the inbox with `(no drop YYYY-MM-DD)`.
- **LES-4.5** In: every `/retro`. Do: read the newest weekly report (`agent-token-usage --last --project .`) and offer each finding as a `cost` entry. Report switched off (`agent-token-usage --status` prints "token report: off"): `agent-token-usage --days 7 --project .` instead. Check: the cost part is in the report, never skipped in silence.
- **LES-4.6** In: approved. Do: apply it, move the entry to `docs/lessons/LOG.md` with "Promoted to". Stack lessons wait in their inbox for `agent-lessons stack-sync`. Code moved away from an ADR: a new ADR replaces it. Check: the row is in `LOG.md`, the entry is gone from the inbox.
- **LES-4.7** In: more than 5 approved rows, or rows in more than one repo. Do: one detached apply session per repo (it reports to the owner); each row agent lands its own PR and reports one line; the session that ran the retro applies nothing itself. The apply step starts in fresh sessions or agents before the retro passes 200k context, also when the owner says "do all". The retro asks for the apply go-ahead in the same reply as its ranked table and starts the apply sessions in the owner's next turn (a turn that a notice started may not be able to start a session). Check: the retro session has no apply commits. Why: 2026-12-20, one session applied 13 rows in 3 repos: 138 main calls, 122 over 150k, peak 451k, 40.5M main tokens; 2026-12-22, a retro over 15 sessions applied its rows itself, reached 310k and the context gate refused its last landing; 2026-12-29, apply sessions were refused in a turn woken by agent notices: one extra owner turn at 265k context.
- **LES-4.9** In: an apply session, before its first edit or brief. Do: check what already covers each row: list the open pull requests and their branches first (`agent-forge pr list`), then the merged ones; a brief that says "check the merged ones" names the open ones too. Check: the result names every open pull request. Why: 2026-12-29, a check on merged work only missed an open pull request that held two rows: an agent built both again (about 10 minutes thrown away), one stop, new step IDs numbered again.
- **LES-4.10** In: an apply session over more than 5 rows. Do: one read-only agent does the check of LES-4.9 and returns a table; write one shared brief plus three lines per agent; the first plan names the hand-over point (after the first wave is started). Check: that point is in the first plan. Why: 2026-12-29, a session for 18 rows started at about 85k, did the check and wrote eight briefs itself: about 45 main calls between 90k and 202k, and its hand-over needed one more owner turn.
- **LES-4.8** In: every `/retro`, without asking. Do: `cleanup.md` in this skill folder. Its part 1 deletes the finished sessions as soon as the audit has written its entries, before any approval; the rest removes or lands the branches they left, last. Check: its report table (CLEAN-4.1).
