---
name: lesson
description: "Capture a gotcha, correction or small decision as a lesson. Invoke with /lesson followed by the lesson text."
disable-model-invocation: true
---

# /lesson

Record one lesson now. It is promoted later by `/retro`.

## 1. Pick the inbox

Ask: where does the fix live?

- **Project lesson**: the fix is in this repo (its code, config, CI, hooks, data, product, brand, deploy), even when a plugin, hook or Claude Code caused it. File: `docs/lessons/inbox.md` in the repo.
- **Stack lesson**: the fix is in the kit (`bootstrap.sh`, `install.sh`, `lessons.sh`, the `lesson` skill, `project-template`, `agent-project-init`) or in server-wide config (`~/.claude`, plugin pins). File: `~/.claude/agent-stack/lessons-inbox.md`.
- Not sure: project. Not inside a repo: stack.
- A stack entry is sent to the public kit repo. Never put a project, repo, path, host, customer or person name in it.

## 2. Append one entry (never rewrite the file)

```
- YYYY-MM-DD | <gotcha|decision|correction|false-positive> | <path, tool or area>
  What: <what happened, one sentence, facts only>
  Rule: <what to do next time, one sentence>
```

- Use today's date. Use the user's words for a correction.
- No secrets, tokens, customer data or personal data in an entry.
- Same lesson already in the inbox: add `(seen again YYYY-MM-DD)` to its `What:` line instead of a new entry.

## 3. Show it

One footer line: `Lesson: <Rule>` (`stack` or `project` in brackets).

Do not promote it now. Promotion happens in `/retro` with user approval.

## 4. Promote (in `/retro`, not now)

Offer `/retro` after `finishing-a-development-branch` on gate-hit work, or when `agent-lessons status` shows over 15 entries. Read this repo's `docs/lessons/inbox.md` and `LOG.md`, then the stack inbox, with the session log.

Misfiled stack entry: its fix is in this repo, or it names this project. Ask approval, then (1) append it to this repo's `docs/lessons/inbox.md`, same format, adding `(moved from stack inbox YYYY-MM-DD)` to its `What:` line, (2) check it is there, (3) remove it from the stack inbox. Never remove first. Entries about another project or the kit stay.

For each entry pick the first rung that fits, then ask for approval:

1. automated check (test, lint, `.opengrep/rules/`, hook, CI)
2. ADR (architecture)
3. `GLOSSARY.md` (a word)
4. `CODING_STANDARDS.md` (judgment, review time)
5. one pointer line in `CLAUDE.md`
6. drop (one-off)

After approval: apply it, move the entry to `docs/lessons/LOG.md` with "Promoted to". Stack lessons wait in their inbox for `agent-lessons stack-sync`. Code moved away from an ADR: a new ADR replaces it.
