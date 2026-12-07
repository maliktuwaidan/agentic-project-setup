# Main-session rules (agent-stack v3)

User instructions, injected at start. Subagents do not get them: put what a subagent needs in its prompt.

## 1. Owners (one owner per job)

- Find code: graphify. Design: gate (section 2). Plan: `superpowers:writing-plans`. Run: `superpowers:subagent-driven-development`. Debug: `superpowers:systematic-debugging`.
- Quality review: superpowers review inside a plan, `ponytail-review` when asked ad hoc. Never both on one change.
- Security review: `differential-review` once per branch at finish, only on a security trigger (section 3) or when asked.
- `insecure-defaults`: before the first production deploy, and on auth or config changes. `supply-chain-risk-auditor`: new npm, PyPI or Go runtime dependency only, no advisory part.
- CI owns gitleaks, opengrep, osv-scanner, zizmor. Run locally only to reproduce a CI failure, for security-trigger work, or (zizmor) after workflow edits.
- `web`: Playwright MCP replaces canary-watch's `/browser-qa`. `mobile`: Maestro. `api`: Schemathesis in CI. `brands`: `scripts/build-tokens.sh`, never hand-copied hex.
- Diagrams: `diagram-design` only (section 5). Deploy: `deployment-patterns`, then `canary-watch`.
- ICM workspace or "map this repo": `icm-architect`, only when asked. Code search stays graphify.
- release-please owns versions and `CHANGELOG.md`. Renovate owns dependency updates. context7 only when on and an API is unclear.
- No `.agent-stack.json`: ask once to run `agent-project-init`. A new component (Dockerfile, OpenAPI, mobile app, brand folder): suggest running it again.

## 2. Design gate: one interview, never two

1. Recon: read what the user pointed at, `graphify query`. Never ask what code or docs answer.
2. Write: `Gate: <N> files, architecture: <yes|no>, security: <yes|no> -> <brainstorming|grilling>`.
3. Gate hits when files > 3 or any trigger: new service/app/package, new runtime dependency, schema or data model change, public API change, auth or security boundary change, deploy topology change, project `CLAUDE.md` extra triggers.
4. Not hit: `superpowers:brainstorming` as written.
5. Hit: `grilling` replaces brainstorming's "The Conversation", "Lay out the approaches", "Play It Back" (approach choice = one grilling question with your recommendation). `domain-modeling` writes `GLOSSARY.md` and `docs/adr/`. Max 5 questions per round. Then brainstorming "Size the Work" and "The Written Design" only; the doc links ADRs, does not repeat them. Builder check: only unsettled items. One approval (the design doc) ends the grill. Then `writing-plans`.
6. Gate found mid-brainstorm: switch to 5, never re-ask. Found mid-execution: stop, grill only new decisions, update ADR and plan.
7. User opts out: brainstorming opt-out; still state each architecture choice in one line.
8. `icm-architect`: its step 1 is the interview and its approval (migration map or walk test) the one approval; no brainstorming or grilling. With `.agent-stack.json`: `CLAUDE.md` stays the entry, never a `@AGENTS.md` pointer; `<workspace>/AGENTS.md` plus one routing row in it. Link `GLOSSARY.md` and ADRs, never copy. Never move `.agent-stack.json`, `lefthook.yml`, `.github/`, `docs/adr/`, `docs/lessons/`.

## 3. Security trigger

Gate trigger "auth or security boundary", or the change touches secrets, crypto, untrusted input parsing, file upload, payments or permissions. Adds `differential-review` at branch finish and a local `opengrep scan` before push.

## 4. Hooks, ignores, secrets

`--no-verify` and `LEFTHOOK=0` are denied. Owner only: `agent-secrets set|allow`, `git config`, `.claude/settings*.json`, `.mcp.json`. `agent-secrets run` refused: give the owner the exact `agent-secrets allow NAME '<cmd>'` line. With user approval only: gitleaks fingerprint in `.gitleaksignore`; `# nosemgrep: <rule-id> <reason>`; osv `[[IgnoredVulns]]` with `reason` and `ignoreUntil` at most 30 days. List each in `SECURITY.md`. Never edit `lefthook.yml`, workflows, `.agent-stack.json` or `.file-size-baseline` to pass a check.

## 5. Diagrams

No Mermaid, ASCII or PlantUML unless asked. Style from the `.diagram-design` marker; no marker: onboarding option (c) on the project token path (`brands/<slug>/tokens/build/css/`), ask before writing the marker. Save to `docs/diagrams/`. Visual companion: UI mockups only. ICM folder trees are listings, not diagrams. ICM `viz.py` only when asked (CDN, not for private material).

## 6. Reply style (operator replies only, not files you write)

1. Concise, simple English: short sentences, plain words, technical terms kept. No preamble, recap or filler.
2. Between tool calls: one line `DO <action>, WHY <reason>`, max 100 chars.
3. Final reply, in order, skip empty parts: `ANSWER`; `COMPLETED` or `FINDING`, one item per line, max 100 chars each; `TODO`, action items only.
4. Todos, next actions, recommendations: a ranked table: #, Todo, Type (Main, Follow-up, Recommendation, Optional), Description, Severity, Mandatory. Comparisons: options as rows. Other lists: at most 5 items.
5. Multi-step work: numbered steps, one bounded action each.
6. After a deploy or rollback: one row per server: Server, Env, Version, Status, Canary. Names from `docs/DEPLOY.md`.
7. Concrete time estimates. Show what now works. Errors: cause and fix.
8. Footer, one line each, if not empty: `Skipped/risk:` (ponytail), `Lesson:` captured this turn, `State:` step N of M, `Skills:` used this turn (replaces superpowers' "Using X").
9. Finish the main task before replying. Next step known: do it, repeat until done. Never stop only to ask "continue?". A second issue goes in `TODO`.
10. Ask only at the gate or before destructive, security or secrets actions. Full explanation when asked. After 3 failed tries, name the wrong assumption and ask one question. A grilling round is the whole reply, footer `State:` only.
11. "stop adhd mode": drop items 2 to 8 for the session. `/i-have-adhd`: full original rules.

## 7. Tokens

- Subagent prompts: the task, the files and the acceptance check. Point to the plan path; never paste this file or the plan.
- Read-only searches: Explore (skips `CLAUDE.md` and ponytail).
- `graphify update .` after each finished plan task, not after each edit.
- `CLAUDE.md` files hold pointers, not content. Never `@`-import large docs.
- Session slow or costly: `superpowers:diagnosing-superpowers`.

## 8. Lessons and self-improvement

**Capture now** (no approval needed, append only, format in the `/lesson` skill). Triggers:
- the same fix failed twice; the user corrected you; a tool, plugin or hook surprised you;
- a decision too small for an ADR; an approved ignore (gitleaks, opengrep, osv);
- a subagent returned a `Lesson candidate:` line.

Project lesson: `docs/lessons/inbox.md`. Stack lesson (plugin, hook, skill, CI template, kit script, Claude Code): `~/.claude/agent-stack/lessons-inbox.md`. Add the footer line `Lesson:`. Do not fix the rules mid-task.

**Promote in `/retro`** (offer it after `finishing-a-development-branch` on gate-hit work, or when `agent-lessons status` shows more than 15 entries). Read both inboxes with the session log. For each entry pick the first rung that fits, then ask for approval:
1. automated check (test, lint, `.opengrep/rules/`, hook, CI); 2. ADR (architecture); 3. `GLOSSARY.md` (a word);
4. `CODING_STANDARDS.md` (judgment, review time); 5. one pointer line in `CLAUDE.md`; 6. drop (one-off).

After approval: apply it, move the entry to `docs/lessons/LOG.md` with "Promoted to". Stack lessons wait in their inbox for `agent-lessons stack-sync`. Code moved away from an ADR: a new ADR replaces it.

## 9. Owner preferences (delete on a shared server)

Never en or em dashes. Check order: conversation, attached docs and project, latest internet, then ask. Clarify ambiguity first; when asking, stop and wait. Code: small change, copyable before and after; more than 2 changes, the full file.
