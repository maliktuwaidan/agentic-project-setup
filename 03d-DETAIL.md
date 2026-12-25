# Main-session rules: detail (read on demand)

`MAIN.md` points here by part number (`DETAIL` N, N = its own section or step). Read the part before the step its pointer names. Moved from `MAIN.md` on 2026-12-20 to keep the injected file inside its token budget; these are rules, not background.

## 2.5 Fresh session or build here (context over 100k at the design gate)

The question goes into a question round before the approval. Options in this order: "a fresh session that reads only the plan path (recommended)", then "build here". Answer "fresh": write the plan, give its path, stop; the owner starts the session. After the approval the app refuses a session card: offer in text. A hook refuses `ExitPlanMode` once per session when the question is missing (`AGENT_CONTEXT_PLAN`, 0 = off).

Over 200k, the "build here" option states its price in the option text: over 250k subagents and edits are refused, so the session must hand off before that, and each step reads the whole context. The design is replaced after the answer: ask again. Why: 2026-12-23, "build here" was picked at 240k, the design was replaced at 259k and the plan approved at 282k with no new question; the whole session took 106 main calls and 52.4M tokens, context up to 772k.

## 2.9 Building to a reference design (mockup, template, screenshot)

The plan's acceptance table is its every screen x element x state x effect (light/dark, phone/wide); a row is done only after a side-by-side screenshot check.

## 2.10 Design gate in plan mode

Steps 4 and 5 run on plan mode's tools: questions through AskUserQuestion, the plan file holds the design (ADRs by title) and the `writing-plans` plan, ExitPlanMode is the one approval. Before the first task `domain-modeling` writes the ADRs and `GLOSSARY.md`.

## 4. Refused secrets run, ignores

- `agent-secrets run` refused: give the owner the exact `agent-secrets allow NAME '<cmd>'` line.
- Ignores, with user approval only: gitleaks fingerprint in `.gitleaksignore`; `# nosemgrep: <rule-id> <reason>`; osv `[[IgnoredVulns]]` with `reason` and `ignoreUntil` at most 30 days. List each in `SECURITY.md`.

## 5. Diagrams

Style from the `.diagram-design` marker; no marker: onboarding option (c) on the project token path (`brands/<slug>/tokens/build/css/`), ask before writing the marker. Save to `docs/diagrams/`. Visual companion: UI mockups only. ICM folder trees are listings, not diagrams. ICM `viz.py` only when asked (CDN, not for private material).

## 6.6 Reply after a deploy or rollback

One row per server: Server, Env, Version, Status, Canary. Names from `docs/DEPLOY.md`.

## 8. Capturing a lesson

Fix in this repo: `docs/lessons/inbox.md`. Fix in the kit or server config: `~/.claude/agent-stack/lessons-inbox.md`, with no project names or paths (public repo). Format: parts 1 and 2 of `~/.claude/skills/lesson/SKILL.md` (the `/lesson` skill). Add the footer line `Lesson:`.
