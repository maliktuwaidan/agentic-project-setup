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
