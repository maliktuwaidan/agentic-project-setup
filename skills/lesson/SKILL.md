---
name: lesson
description: "Capture a gotcha, correction, small decision or token cost hot spot as a lesson. Invoke with /lesson followed by the lesson text."
disable-model-invocation: true
---

# /lesson

Record one lesson now. It is promoted later by `/retro`.

## 1. Pick the inbox

Ask: where does the fix live?

- **Project lesson**: the fix is in this repo (its code, config, CI, hooks, data, product, brand, deploy), even when a plugin, hook or Claude Code caused it. File: `docs/lessons/inbox.md` in the repo.
- **Stack lesson**: the fix is in the kit (`bootstrap.sh`, `install.sh`, `lessons.sh`, the `lesson` skill, `agent-hiccups` triggers, `project-template`, `agent-project-init`) or in server-wide config (`~/.claude`, plugin pins). File: `~/.claude/agent-stack/lessons-inbox.md`.
- Not sure: project. Not inside a repo: stack.
- A stack entry is sent to the public kit repo. Never put a project, repo, path, host, customer or person name in it.
- Cost lessons route the same way: a repo script or project rule is project; a `token-cost` rule, `lean-worker`, an audit budget or a kit script is stack.

## 2. Append one entry (never rewrite the file)

```
- YYYY-MM-DD | <gotcha|decision|correction|false-positive|cost|hiccup|detector-gap> | <path, tool or area>
  What: <what happened, one sentence, facts only>
  Cost: <cost and hiccup entries: calls, context per call, tokens, time lost; source (agent-token-usage, agent-hiccups)>
  Rule: <what to do next time, one sentence>
```

- `cost` triggers: an agent over 40 calls or 150k context; the same check run by hand a third time; a step that took many calls where one script or chained call would do; an `agent-token-usage` finding. No numbers yet: run `agent-token-usage --project .` first.

- Use today's date. Use the user's words for a correction.
- No secrets, tokens, customer data or personal data in an entry.
- Same lesson already in the inbox: add `(seen again YYYY-MM-DD)` to its `What:` line instead of a new entry.

## 3. Show it

One footer line: `Lesson: <Rule>` (`stack` or `project` in brackets).

Do not promote it now. Promotion happens in `/retro` with user approval.

## 4. Promote (in `/retro`, not now)

Offer `/retro` after `finishing-a-development-branch` on gate-hit work, or when `agent-lessons status` says run `/retro`. First run the hiccup audit: `hiccups.md` in this skill folder. Then read this repo's `docs/lessons/inbox.md` and `LOG.md`, then the stack inbox, with the session log.

Misfiled stack entry: its fix is in this repo, or it names this project. Ask approval, then (1) append it to this repo's `docs/lessons/inbox.md`, same format, adding `(moved from stack inbox YYYY-MM-DD)` to its `What:` line, (2) check it is there, (3) remove it from the stack inbox. Never remove first. Entries about another project or the kit stay.

For each entry pick the first rung that fits, then ask for approval:

1. automated check (test, lint, `.opengrep/rules/`, hook, CI)
2. ADR (architecture)
3. `GLOSSARY.md` (a word)
4. `CODING_STANDARDS.md` (judgment, review time)
5. one pointer line in `CLAUDE.md`
6. drop (one-off)

For a `cost` entry the first rung is a script or check (one command for repeated hand runs, a budget in `agent-token-audit`); next a row in the `token-cost` skill (stack; `SKILL.md` stays under 4,500 tok, tool gotchas and handover rows go in its `gotchas.md`) or a project rule, with its `Why:` numbers and date. Never drop a cost entry without numbers that show it is gone. After promotion, the next `agent-token-usage` run must show the drop; no drop: back to the inbox with `(no drop YYYY-MM-DD)`.

Also read the newest weekly report (`agent-token-usage --last --project .`) for this repo's cost findings, and offer each as a `cost` entry. The report can be switched off (`agent-token-usage --status` prints "token report: off"): then run `agent-token-usage --days 7 --project .` instead. Never skip the cost part in silence.

After approval: apply it, move the entry to `docs/lessons/LOG.md` with "Promoted to". Stack lessons wait in their inbox for `agent-lessons stack-sync`. Code moved away from an ADR: a new ADR replaces it.

Applying more than 5 approved rows, or rows in more than one repo: one detached apply session per repo (it reports to the owner), and each row agent lands its own PR and reports one line; the session that ran the retro applies nothing itself. Why: 2026-12-20, one session applied 13 rows in 3 repos: 138 main calls, 122 over 150k context, median 301k, peak 451k, 40.5M main tokens, and it sent a release at 424k. The apply step starts in fresh sessions or agents before the retro passes 200k context, also when the owner says "do all". Why: 2026-12-22, a retro over 15 sessions applied its rows itself, reached 310k and the context gate refused its last landing.

Always and without asking: `cleanup.md` in this skill folder. Its part 1 deletes the finished sessions as soon as the audit has written its entries, before any approval; the rest removes or lands the branches they left, last.
