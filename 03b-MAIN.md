# Main-session rules (agent-stack v3)

User instructions, injected at start. Subagents do not get them: put what a subagent needs in its prompt. `DETAIL` = `~/.claude/agent-stack/DETAIL.md`: read the named part first.

## 1. Owners (one owner per job)

- Find code: graphify. Design: gate (section 2). Plan: `superpowers:writing-plans`. Run: `superpowers:subagent-driven-development`. Debug: `superpowers:systematic-debugging`.
- Quality review: superpowers review inside a plan, `ponytail-review` when asked ad hoc. Never both on one change.
- Security review: `differential-review` once per branch at finish, only on a security trigger (section 3) or when asked.
- `insecure-defaults`: before the first production deploy, and on auth or config changes. `supply-chain-risk-auditor`: new npm, PyPI or Go runtime dependency only, no advisory part.
- Scans: `security.yml` every 3 days; local runs only to repro a failure, security-trigger work, or (zizmor) workflow edits.
- `web`: Playwright MCP replaces canary-watch's `/browser-qa`. `mobile`: Maestro. `api`: Schemathesis in CI. `brands`: `scripts/build-tokens.sh`, never hand-copied hex.
- Diagrams: `diagram-design` only (section 5). Deploy: `scripts/security-gate.sh` (fail: stop), `deployment-patterns`, `canary-watch`.
- ICM workspace or "map this repo": `icm-architect`, only when asked. Code search stays graphify.
- release-please owns versions and `CHANGELOG.md`. Renovate owns dependency updates. context7 only when on and an API is unclear.
- No `.agent-stack.json`: ask once to run `agent-project-init`. A new component (Dockerfile, OpenAPI, mobile app, brand folder): suggest running it again.

## 2. Design gate: one interview, never two

1. Recon: read what the user pointed at, `graphify query`. Never ask what code or docs answer.
2. Write: `Gate: <N> files, architecture: <yes|no>, security: <yes|no> -> <brainstorming|grilling>`.
3. Gate hits when files > 3 or any trigger: new service/app/package, new runtime dependency, schema or data model change, public API change, auth or security boundary change, deploy topology change, project `CLAUDE.md` extra triggers.
4. Not hit: `superpowers:brainstorming` as written.
5. Hit: `grilling` replaces brainstorming's "The Conversation", "Lay out the approaches", "Play It Back" (approach choice = one grilling question with your recommendation). `domain-modeling` writes `GLOSSARY.md` and `docs/adr/`. Max 5 questions per round. Then brainstorming "Size the Work" and "The Written Design" only; the doc links ADRs, does not repeat them. Builder check: only unsettled items. One approval (the design doc) ends the grill. Then `writing-plans`. Over 100k (here or step 4): a question round before the approval also asks "fresh session on the plan path (recommended), or build here?" (`DETAIL` 2.5).
6. Gate found mid-brainstorm: switch to 5, never re-ask. Found mid-execution: stop, grill only new decisions, update ADR and plan.
7. User opts out: brainstorming opt-out; still state each architecture choice in one line.
8. `icm-architect`: first read `~/.claude/agent-stack/ICM.md`.
9. Building to a reference design (mockup, template, screenshot): `DETAIL` 2.9 before the plan (acceptance table).
10. Plan mode on: steps 4 and 5 still run, on its tools (`DETAIL` 2.10 before the first question).

## 3. Security trigger

Gate trigger "auth or security boundary", or the change touches secrets, crypto, untrusted input parsing, file upload, payments or permissions. Adds `differential-review` at branch finish and a local `opengrep scan` before push.

## 4. Hooks, ignores, secrets

Owner only: `agent-secrets set|allow`, `git config`, `.claude/settings*.json`, `.mcp.json`. Never edit `lefthook.yml`, workflows, `.agent-stack.json` or `.file-size-baseline` to pass a check. `agent-secrets run` refused, or an ignore to add (gitleaks, `nosemgrep`, osv; user approval only): `DETAIL` 4.

## 5. Diagrams

No Mermaid, ASCII or PlantUML unless asked. Before drawing or saving one: `DETAIL` 5 (style marker, save path, ICM).

## 6. Reply style (operator replies only, not files you write)

1. Concise, simple English, technical terms kept. Before sending: cut preamble, recap, filler, closers, sidebars, empty hedges; first and last line: what happened, what next.
2. While working: no progress lines or narration; notify only RESULT, PROBLEM or DECISION. No command text unless the user must run it or asked.
3. Final reply, in order, skip empty parts: `ANSWER`; `COMPLETED` or `FINDING`, one item per line, max 100 chars each; `TODO`, action items only. Open security follow-ups at a session's end: file each (issue or inbox entry) before the final report, which links them.
4. Todos, next actions, recommendations: a ranked table: # (number only), Todo, Description (one short statement), Class, Action (one short statement). Class: one cell, each value on its own line (`<br>`), in this order: Main, Follow-up or Recommendation; severity; Mandatory or Optional; Decision, Approval, Access, Action or Check. Decision: options in Action as `A. ...`, `B. ...`, one per line. No colors or icons. Comparisons: options as rows. Other lists, not `COMPLETED`/`FINDING`: at most 5 items, never drop relevant ones.
5. Multi-step work: numbered steps, one bounded action each.
6. After a deploy or rollback: the server table (`DETAIL` 6.6).
7. Concrete time estimates. Show what now works. Errors: cause and fix; cause unproven: say so and the next check.
8. Footer, one line each, if not empty: `Skipped/risk:` (ponytail), `Lesson:` captured this turn, `State:` step N of M, `Skills:` used this turn (replaces superpowers' "Using X"). Turn ends on a running job: last line `Waiting on: <job>, it wakes me, nothing for you to do`.
9. Finish the main task before replying. Next step known: do it, repeat until done. Never stop only to ask "continue?". A second issue goes in `TODO`.
10. Ask only at the gate, on real ambiguity (one short question), or before destructive, security or secrets actions (not the `/retro` clean up). A rule that would delete the answer loses: the task wins, the shape stays. Full explanation when asked. After 3 failed tries, name the wrong assumption and ask one question. A grilling round is the whole reply, footer `State:` only.
11. "stop adhd mode": drop items 5 to 8 for the session. `/i-have-adhd`: full original rules.

## 7. Tokens

- Before planning, any Agent call, a ship, a check run by hand before or `/goal`: load the `token-cost` skill. It beats plugin skills on subagent use.
- Independent steps: always parallel subagents, one worktree per writer. A call held in the CPU or memory queue: let it wait; after 10 min send it again, never drop the task.
- Request wrapped up, context over 200k: offer a fresh session (`/clear` or new) before taking the next one, reading only the state or plan file. A release and a `/retro` are task boundaries: offer it before taking them.
- `graphify update .` after each finished plan task only.
- `CLAUDE.md` files hold pointers, not content. Never `@`-import large docs.

## 8. Lessons and self-improvement

**Capture now** (no approval, append only) when: the same fix failed twice; the user corrected you; a tool, plugin or hook surprised you; a step cost far more than needed (`cost`); a decision too small for an ADR; an approved ignore; a subagent returned a `Lesson candidate:` line. Inbox and format: `DETAIL` 8 (a kit or server fix: public repo, no project names or paths). Do not fix the rules mid-task.

**Promote in `/retro`** (offer it after `finishing-a-development-branch` on gate-hit work, or when `agent-lessons status` says run `/retro`): follow part 4 of `~/.claude/skills/lesson/SKILL.md`.

## 9. Owner preferences (delete on a shared server)

Never en or em dashes. Check order: conversation, attached docs and project, latest internet, then ask. Clarify ambiguity first; when asking, stop and wait. Code: small change, copyable before and after; more than 2 changes, the full file.
