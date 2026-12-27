# Main-session rules: detail (read on demand)

`MAIN.md` points here by step ID. Read the step before you do what its pointer names. These are rules, not background.

## 2. Design gate

- **DETAIL-2.5** In: context over 100k at the design gate, before the approval. Do, in order:
  1. Ask in a question round: "a fresh session that reads only the plan path (recommended)", then "build here".
  2. Over 200k: the "build here" option states its price: over 250k subagents and edits are refused, so the session must hand off before that, and each step reads the whole context.
  3. Answer "fresh": write the plan, give its path, stop; the owner starts the session.
  4. The design is replaced after the answer: ask again.

  Check: the answer came before the approval. A hook can refuse the plan approval once per session when the question is missing (`AGENT_CONTEXT_PLAN`, 0 = off). Why: 2026-12-23, "build here" was picked at 240k, the design was replaced at 259k and approved at 282k with no new question: 106 main calls, 52.4M tokens, context up to 772k.
- **DETAIL-2.9** In: building to a reference design (mockup, template, screenshot). Do: the plan's acceptance table is its every screen x element x state x effect (light/dark, phone/wide). Check: a row is done only after a side-by-side screenshot.
- **DETAIL-2.10** In: the design gate in plan mode. Do: questions through the question tool; the plan file holds the design (ADRs by title) and the `writing-plans` plan; the plan approval is the one approval; before the first task `domain-modeling` writes the ADRs and `GLOSSARY.md`. Check: ADR files exist before the first task.

## 4. Refused secrets run, ignores

- **DETAIL-4.1** In: `agent-secrets run` is refused. Do: give the owner the exact `agent-secrets allow NAME '<cmd>'` line. Check: it is in a `TODO` row.
- **DETAIL-4.2** In: an ignore the user approved. Do: gitleaks: fingerprint in `.gitleaksignore`; opengrep: `# nosemgrep: <rule-id> <reason>`; osv: `[[IgnoredVulns]]` with `reason` and `ignoreUntil` at most 30 days. Check: it is listed in `SECURITY.md`.

## 5. Diagrams

- **DETAIL-5.1** In: before drawing or saving a diagram. Do: style from the `.diagram-design` marker; no marker: onboarding option (c) on the project token path (`brands/<slug>/tokens/build/css/`), ask before writing the marker. Visual companion: UI mockups only. ICM folder trees are listings, not diagrams; ICM `viz.py` only when asked (CDN, not for private material). Check: saved to `docs/diagrams/`.

## 6. Reply after a deploy or rollback

- **DETAIL-6.6** In: a deploy or rollback ran. Do: one row per server: Server, Env, Version, Status, Canary; names from `docs/DEPLOY.md`. Check: every server involved has a row.

## 8. Capturing a lesson

- **DETAIL-8.1** In: a lesson to capture (MAIN-8.1). Do: fix in this repo: `docs/lessons/inbox.md`. Fix in the kit or server config: `~/.agents/agent-stack/lessons-inbox.md`, with no project names or paths (public repo). Format: parts 1 and 2 of the `lesson` skill. Check: the entry is in the file, footer `Lesson:`.
