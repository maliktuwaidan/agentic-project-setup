# Main-session rules: detail (read on demand)

`MAIN.md` points here by step ID. Read the step before you do what its pointer names. These are rules, not background.

## 1. End goal (CORE-12)

End goal = what must be true when the work is done, in the user's words. It is not your AI tool's goal feature (TOOLS.md), which may hold the same text.

- **DETAIL-1.1** In: a conversation, subagent or headless run starts. Do: take the end goal from the user's message, or from the `Goal:` line of your brief, with the proof that it is met. Several steps: write it as the first line of the plan or state file. Unclear or missing: ask (REPLY-10); a subagent reports it as a blocker. Check: one line, with its proof.
- **DETAIL-1.2** In: the next step after a finished step, a detour, an error, a compaction or a notice. Do: hold that step against the end goal (from context; read the file only after a compaction). It does not bring the goal closer: leave it, or make it one `TODO` row, and go back to the goal. Class of that row: `Follow-up` for a fault you found or a thing the user raised; `Recommendation` for an idea to make something better, and only when it passes REPLY-4. The user changes the goal: write the new one, the last one counts. Check: the step serves the goal or a rule that binds you.
- **DETAIL-1.3** In: you start a subagent, a nested conversation or a headless run. Do: its brief begins with two lines: `Goal: <the end goal, unchanged>` and `Part: <what this run delivers for it>`. What it starts gets the same `Goal:` line. It does its part only, never a wider or a new goal. Check: both lines are in every brief.
- **DETAIL-1.4** In: before you end or report. Do: compare the result with the end goal, item by item. Not met: go on (REPLY-9), or say what is missing and why. Check: the reply or report says met, or what is left.

## 2. Design gate

- **DETAIL-2.5** In: context over 100k at the design gate, before the approval. Do, in order:
  1. Ask in a question round: "a fresh session that reads only the plan path (recommended)", then "build here".
  2. Over 200k: the "build here" option states its price: over 250k subagents and edits are refused, so the session must hand off before that, and each step reads the whole context.
  3. Answer "fresh": write the plan, give its path, stop; the owner starts the session.
  4. The design is replaced after the answer: ask again.

  Check: the answer came before the approval. A hook can refuse the plan approval once per session when the question is missing (`AGENT_CONTEXT_PLAN`, 0 = off). Why: 2026-12-23, "build here" was picked at 240k, the design was replaced at 259k and approved at 282k with no new question: 106 main calls, 52.4M tokens, context up to 772k.
- **DETAIL-2.9** In: building to a reference design (mockup, template, screenshot). Do: the plan's acceptance table is its every screen x element x state x effect (light/dark, phone/wide). Check: a row is done only after a side-by-side screenshot.
- **DETAIL-2.10** In: the design gate in plan mode. Do: questions through the question tool; the plan file holds the design (ADRs by title) and the `writing-plans` plan; the plan approval is the one approval; before the first task `domain-modeling` writes the ADRs and `GLOSSARY.md`. Check: ADR files exist before the first task.
- **DETAIL-2.11** In: the gate hits (MAIN-2.5). Do, in order:
  1. `grilling` replaces brainstorming's "The Conversation", "Lay out the approaches" and "Play It Back": an approach is one question with your recommendation; no limit on the number of questions.
  2. `domain-modeling` writes `GLOSSARY.md` and `docs/adr/`.
  3. Of brainstorming only "Size the Work" and "The Written Design" run: the doc links ADRs, never repeats them; its builder check covers unsettled items only.
  4. Before the design doc or plan goes to the owner, one read-only agent checks each of its facts against the code (files, schema, access, release path).
  5. `.auto.build` is `true` in `.agent-stack.json`: `AUTO.md` beside this file, from AUTO-1.1.

  Check: one interview, and one approval, of the design doc. Why (4): 2026-12-29, a plan shown before any check against the code got "revalidate" 3 times and was rewritten: about 520 s and two plan rounds at 214k to 263k context.

## 3. Packages, libraries, imported components

- **DETAIL-3.1** In: before you install a package or library, or import a component (also one that brings its own packages). Do, in order:
  1. Look for it, and for one that does the same job: manifest, lockfile, workspace packages, existing imports and components (graphify, `grep`, the package manager's list command).
  2. Found: use that one from where it is. Too old: update it there, never add a second version beside it.
  3. Not found: write one line in the plan before installing: `Reuse: <package> <version>, installed in <one place>, imported through <one place>, used by <list>`.
  4. A component that brings its own copy: make it use the project's copy (peer dependency, shared or external import, the package manager's dedupe).
  5. Keep it simple: one user imports it directly; a shared module or wrapper only from the second user on, and only when it is smaller than the repeated code. No new layer, registry or build step for reuse alone.
  6. Reuse is not possible (two major versions needed, a separate deploy unit with its own lockfile, a licence): say why and ask the user. A new runtime dependency still hits the design gate (MAIN-2.3).

  Check: the package manager's list shows one version, `grep` shows no second import path for the same job, and the `Reuse:` line is in the plan.
- **DETAIL-3.2** In: you find a double that was there before. Do: do not clean it up inside another task: one `TODO` row with both places. Check: the row is there.

## 4. Refused secrets run, ignores

- **DETAIL-4.1** In: `agent-secrets run` is refused. Do: give the owner the exact `agent-secrets allow NAME '<cmd>'` line. Check: it is in a `TODO` row.
- **DETAIL-4.2** In: an ignore the user approved. Do: gitleaks: fingerprint in `.gitleaksignore`; opengrep: `# nosemgrep: <rule-id> <reason>`; osv: `[[IgnoredVulns]]` with `reason` and `ignoreUntil` at most 30 days. Check: it is listed in `SECURITY.md`.

## 5. Diagrams

- **DETAIL-5.1** In: before drawing or saving a diagram. Do: style from the `.diagram-design` marker; no marker: onboarding option (c) on the project token path (`brands/<slug>/tokens/build/css/`), ask before writing the marker. Visual companion: UI mockups only. ICM folder trees are listings, not diagrams; ICM `viz.py` only when asked (CDN, not for private material). Check: saved to `docs/diagrams/`.

## 6. Reply after a deploy or rollback

- **DETAIL-6.6** In: a deploy or rollback ran. Do: one row per server: Server, Env, Version, Status, Canary; names from `docs/DEPLOY.md`. Check: every server involved has a row.

## 8. Capturing a lesson

- **DETAIL-8.1** In: a lesson to capture (MAIN-8.1). Do: fix in this repo: `docs/lessons/inbox.md`. Fix in the kit or server config: `~/.agents/agent-stack/lessons-inbox.md`, with no project names or paths (public repo). Format: parts 1 and 2 of the `lesson` skill. Check: the entry is in the file, footer `Lesson:`.

## 9. Project docs (`docs/project/`)

The first `>` line of each file says what belongs in it. Read only the one the task needs; none of them is loaded at the start.

- **DETAIL-9.1** In: `docs/project/` is missing, or `sh scripts/check-docs.sh` fails. Do, in order:
  1. Missing: `agent-project-init` (MAIN-1.2).
  2. Replace each `[fill: ...]` from what the code, config, workflows and older docs show. One home per fact: link `docs/DEPLOY.md`, `PRODUCTS.md`, `GLOSSARY.md` or an ADR, never copy it.
  3. A fact the repo does not show (a server role, a region, who the users are): ask the owner for all of them in one round, never invent one.
  4. This repo really lacks the topic: the one line `Not applicable: <reason>`. Never in `architecture.md`, `technology-stack.md`, `product-design.md`.

  Check: the script passes, and each claim has a file that shows it or an answer of the owner.
- **DETAIL-9.2** In: writing in `docs/project/`. Do: short, tables and Mermaid, one topic per file, at most about 15 boxes per diagram (more: a second diagram). Leave out what one look at the code tells. Role names only: no IP address, private host name, account number or secret value, also in a private repo. Check: read your own diff for them; the diagram draws.
- **DETAIL-9.3** In: a change makes a project doc untrue (a part, flow, pipeline, instance, port, integration, job, role, package or feature). Do: update that doc in the same pull request. Check: the pull request's checklist. No script sees this one.
- **DETAIL-9.4** In: the owner asks to revalidate the project, or its docs. Do: hold each doc against the code and correct it; a topic the files do not cover (data model, test strategy, runbook, risks): add a file for it in `docs/project/`, which the check then holds to the same rule. Check: the reply lists each doc as right, corrected or added.
