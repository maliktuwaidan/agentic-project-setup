# Main-session rules: detail (read on demand)

`MAIN.md` points here by step ID. Read step before doing what its pointer names. Rules, not background.

## 1. End goal (CORE-12)

End goal = what must be true when work is done, in user's words. Not your AI tool's goal feature (TOOLS.md), which may hold same text.

- **DETAIL-1.1** In: a conversation, subagent or headless run starts. Do: take end goal and proof that it is met from user's message, or from `Goal:` line of your brief. Several steps: first line of plan or state file. Unclear or missing: ask (REPLY-10); subagent: report as blocker. Check: one line, with its proof.
- **DETAIL-1.2** In: next step after finished step, detour, error, compaction or notice. Do: hold it against end goal (from context; read file only after compaction). Does not bring goal closer: leave it, or one `TODO` row, back to goal. Class: `Follow-up` for fault you found or thing user raised; `Recommendation` for idea to improve, only when it passes REPLY-4. User changes goal: write new one, last one counts. Check: step serves goal or rule that binds you.
- **DETAIL-1.3** In: you start subagent, nested conversation or headless run. Do: its brief begins with two lines: `Goal: <the end goal, unchanged>` and `Part: <what this run delivers for it>`. What it starts gets same `Goal:` line. It does its part only, never a wider or new goal. Check: both lines are in every brief.
- **DETAIL-1.4** In: before you end or report. Do: compare result with end goal, item by item. Not met: go on (REPLY-9), or say what is missing and why. Check: reply says met, or what is left.

## 2. Design gate

- **DETAIL-2.5** In: context over 100k at design gate, before approval. Do, in order:
  1. Ask in question round: "a fresh session that reads only the plan path (recommended)", then "build here".
  2. Over 200k: "build here" option states its price: each step reads whole context; over 250k subagents and edits are refused, so session must hand off before.
  3. Answer "fresh": write plan, give its path, stop; owner starts session.
  4. The design is replaced after answer: ask again.

  Check: answer came before approval. A hook can refuse plan approval once per session when question is missing (`AGENT_CONTEXT_PLAN`, 0 = off). Why: 2026-12-23, "build here" picked at 240k, design replaced at 259k, approved at 282k with no new question: 106 main calls, 52.4M tokens, context up to 772k.
- **DETAIL-2.9** In: building to reference design (mockup, template, screenshot). Do: plan's acceptance table = its every screen x element x state x effect (light/dark, phone/wide). Check: row is done only after side-by-side screenshot.
- **DETAIL-2.10** In: design gate in plan mode. Do: questions through question tool; plan file holds design (ADRs by title) and `writing-plans` plan; plan approval is the one approval; before first task `domain-modeling` writes ADRs and `GLOSSARY.md`. Check: ADR files exist before first task.
- **DETAIL-2.11** In: gate hits (MAIN-2.5). Do, in order:
  1. `grilling` replaces brainstorming's "The Conversation", "Lay out the approaches", "Play It Back": an approach is one question with your recommendation; no limit on number of questions.
  2. `domain-modeling` writes `GLOSSARY.md` and `docs/adr/`.
  3. Of brainstorming only "Size the Work" and "The Written Design" run: doc links ADRs, never repeats them; its builder check covers unsettled items only.
  4. Before design doc or plan goes to owner, one read-only agent checks each of its facts against code (files, schema, access, release path).
  5. `.auto.build` is `true` in `.agent-stack.json`: `AUTO.md` beside this file, from AUTO-1.1.

  Check: one interview, one approval, of design doc. Why (4): 2026-12-29, plan shown before any check against code got "revalidate" 3 times, was rewritten: about 520 s, two plan rounds at 214k to 263k context.

## 3. Packages, libraries, imported components

- **DETAIL-3.1** In: before you install a package or library, or import a component (also one that brings its own packages). Do, in order:
  1. Look for it, or one that does same job: manifest, lockfile, workspace packages, existing imports and components (graphify, `grep`, package manager's list command).
  2. Found: use it from where it is. Too old: update it there, never add a second version.
  3. Not found: one line in plan before installing: `Reuse: <package> <version>, installed in <one place>, imported through <one place>, used by <list>`.
  4. Component that brings its own copy: make it use project's copy (peer dependency, shared or external import, package manager's dedupe).
  5. Keep it simple: one user imports it directly; shared module or wrapper only from second user on, only when smaller than repeated code. No new layer, registry or build step for reuse alone.
  6. Reuse not possible (two major versions needed, separate deploy unit with own lockfile, licence): say why, ask user. New runtime dependency still hits design gate (MAIN-2.3).

  Check: package manager's list shows one version, `grep` shows no second import path for same job, and `Reuse:` line is in plan.
- **DETAIL-3.2** In: you find an older double. Do: no clean up inside another task: one `TODO` row with both places. Check: row is there.

## 4. Refused secrets run, ignores

- **DETAIL-4.1** In: `agent-secrets run` is refused. Do: give owner exact `agent-secrets allow NAME '<cmd>'` line. Check: it is in a `TODO` row.
- **DETAIL-4.2** In: an ignore user approved. Do: gitleaks: fingerprint in `.gitleaksignore`; opengrep: `# nosemgrep: <rule-id> <reason>`; osv: `[[IgnoredVulns]]` with `reason` and `ignoreUntil` at most 30 days. Check: it is listed in `SECURITY.md`.

## 5. Diagrams

- **DETAIL-5.1** In: before drawing or saving a diagram. Do: style from `.diagram-design` marker; no marker: onboarding option (c) on project token path (`brands/<slug>/tokens/build/css/`), ask before writing marker. Visual companion: UI mockups only. ICM folder trees are listings, not diagrams; ICM `viz.py` only when asked (CDN, not for private material). Check: saved to `docs/diagrams/`.

## 6. Reply after a deploy or rollback

- **DETAIL-6.6** In: a deploy or rollback ran. Do: one row per server: Server, Env, Version, Status, Canary; names from `docs/DEPLOY.md`. Check: every server involved has row.

## 8. Capturing a lesson

- **DETAIL-8.1** In: a lesson to capture (MAIN-8.1). Do: fix in this repo: `docs/lessons/inbox.md`. Fix in kit or server config: `~/.agents/agent-stack/lessons-inbox.md`, no project names or paths (public repo). Format: parts 1 and 2 of `lesson` skill. Check: entry is in file, footer `Lesson:`.

## 9. Project docs (`docs/project/`)

First `>` line of each file says what belongs in it. Read only the one your task needs; none is loaded at start.

- **DETAIL-9.1** In: `docs/project/` is missing, or `sh scripts/check-docs.sh` fails. Do, in order:
  1. Missing: `agent-project-init` (MAIN-1.2).
  2. Replace each `[fill: ...]` from what code, config, workflows and older docs show. One home per fact: link `docs/DEPLOY.md`, `PRODUCTS.md`, `GLOSSARY.md` or an ADR, never copy.
  3. Fact repo does not show (server role, region, who users are): ask owner for all in one round, never invent.
  4. Repo really lacks topic: one line `Not applicable: <reason>`. Never in `architecture.md`, `technology-stack.md`, `product-design.md`.

  Check: script passes; each claim has file that shows it, or owner's answer.
- **DETAIL-9.2** In: writing in `docs/project/`. Do: short, tables and Mermaid, one topic per file, at most about 15 boxes per diagram (more: second diagram). Leave out what one look at code tells. Role names only: no IP address, private host name, account number or secret value, also in private repo. Check: read your own diff for them; diagram draws.
- **DETAIL-9.3** In: a change makes project doc untrue (part, flow, pipeline, instance, port, integration, job, role, package, feature). Do: update that doc in same pull request. Check: pull request's checklist; no script sees this one.
- **DETAIL-9.4** In: owner asks to revalidate project, or its docs. Do: hold each doc against code, correct it; topic no file covers (data model, test strategy, runbook, risks): add file for it in `docs/project/`, held to same check. Check: reply lists each doc as right, corrected or added.
