---
name: lesson
description: "Capture a gotcha, correction or small decision as a lesson. Invoke with /lesson followed by the lesson text."
disable-model-invocation: true
---

# /lesson

Record one lesson now. It is promoted later by `/retro`.

## 1. Pick the inbox

- **Project lesson** (this repo's code, data, product, brand, deploy): `docs/lessons/inbox.md` in the repo.
- **Stack lesson** (a plugin, hook, skill, CI template, `agent-project-init`, `bootstrap.sh`, Claude Code behavior): `~/.claude/agent-stack/lessons-inbox.md`.
- Not sure: project.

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

Offer `/retro` after `finishing-a-development-branch` on gate-hit work, or when `agent-lessons status` shows over 15 entries. Read both inboxes with the session log. For each entry pick the first rung that fits, then ask for approval:

1. automated check (test, lint, `.opengrep/rules/`, hook, CI)
2. ADR (architecture)
3. `GLOSSARY.md` (a word)
4. `CODING_STANDARDS.md` (judgment, review time)
5. one pointer line in `CLAUDE.md`
6. drop (one-off)

After approval: apply it, move the entry to `docs/lessons/LOG.md` with "Promoted to". Stack lessons wait in their inbox for `agent-lessons stack-sync`. Code moved away from an ADR: a new ADR replaces it.
