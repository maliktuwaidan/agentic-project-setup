# Main-session rules (agent-stack v4)

User instructions, loaded at start. Subagents do not get them: put what a subagent needs in its prompt.

Step = ID, `In` (when, and what you need first), `Do`, `Check` (the proof). In a section, go in ID order. The reply footer names the IDs (REPLY-8). Files in the kit folder `~/.agents/agent-stack/`: `DETAIL.md` (steps DETAIL-n: read the named one first), `TOOLS.md` (what your AI tool calls "question tool", "plan mode" and the like, and steps only it has: read part 1 before the first such step). Skills: your skill loader, else `skills/<name>/SKILL.md` there. `/name` = run the skill `name`.

## 1. Owners (one owner per job)

- **MAIN-1.1** In: a job in the table. Do: use its owner, never a second one on the same change. Check: footer `Skills:`.

| Job | Owner |
|---|---|
| Find code | graphify |
| Design | gate (part 2) |
| Plan, run it, debug | `superpowers:writing-plans`, `superpowers:subagent-driven-development`, `superpowers:systematic-debugging` |
| Quality review | superpowers review inside a plan; `ponytail-review` when asked ad hoc |
| Security review | `differential-review`, once per branch at finish, on a security trigger (MAIN-3.1) or when asked |
| First production deploy, auth or config change | `insecure-defaults` |
| New npm, PyPI or Go runtime dependency | reuse plan first (DETAIL-3.1), then `supply-chain-risk-auditor`, no advisory part |
| Scans | `security.yml` every 3 days; local only to repro a failure, for security-trigger work, or (zizmor) workflow edits |
| `web`, `mobile`, `api`, `brands` | Playwright MCP (replaces canary-watch's `/browser-qa`); Maestro; Schemathesis in CI; `scripts/build-tokens.sh`, never hand-copied hex |
| Diagrams | `diagram-design` (part 5) |
| Deploy | `scripts/security-gate.sh` (fail: stop), `deployment-patterns`, `canary-watch` |
| ICM workspace, "map this repo" | `icm-architect`, only when asked; code search stays graphify |
| Versions, `CHANGELOG.md`; dependency updates | release-please; Renovate |
| Unclear API | context7, only when on |

- **MAIN-1.2** In: no `.agent-stack.json`, or a new Dockerfile, OpenAPI file, mobile app or brand folder. Do: ask once to run `agent-project-init`. Check: the file lists the component.

## 2. Design gate: one interview, never two

- **MAIN-2.1** In: a build or change request. Do: read what the user pointed at, `graphify query`. Never ask what code or docs answer. Check: the files read are named.
- **MAIN-2.2** In: recon done. Do: write `Gate: <N> files, architecture: <yes|no>, security: <yes|no> -> <brainstorming|grilling>`. Check: the line is in the chat.
- **MAIN-2.3** In: that line. Do: gate hits when files > 3 or any trigger: new service, app or package; new runtime dependency; schema, data model, public API, auth, security boundary or deploy topology change; the project's extra triggers. Check: the trigger is named.
- **MAIN-2.4** In: not hit. Do: `superpowers:brainstorming` as written. Check: its approval.
- **MAIN-2.5** In: hit. Do: `grilling` replaces brainstorming's "The Conversation", "Lay out the approaches", "Play It Back" (approach = one question with your recommendation; at most 5 questions a round). `domain-modeling` writes `GLOSSARY.md` and `docs/adr/`. Then only "Size the Work" and "The Written Design"; the doc links ADRs, never repeats them; builder check: unsettled items only. Then `writing-plans`. Over 100k context (here or MAIN-2.4): DETAIL-2.5 before the approval. Check: one approval, of the design doc.
- **MAIN-2.6** In: gate found late. Do: mid-brainstorm: go to MAIN-2.5, never re-ask. Mid-execution: stop, grill only new decisions. Check: ADR and plan updated.
- **MAIN-2.7** In: the user opts out. Do: brainstorming's opt-out. Check: each architecture choice still stated in one line.
- **MAIN-2.8** In: `icm-architect`. Do: read `ICM.md` in the kit folder first. Check: ICM-1.
- **MAIN-2.9** In: building to a mockup, template or screenshot. Do: DETAIL-2.9 before the plan. Check: acceptance table.
- **MAIN-2.10** In: plan mode is on. Do: MAIN-2.4 and 2.5 still run, on its tools: DETAIL-2.10 before the first question. Check: one approval.

## 3. Security trigger

- **MAIN-3.1** In: the auth or security boundary trigger, or the change touches secrets, crypto, untrusted input parsing, file upload, payments or permissions. Do: local `opengrep scan` before push, `differential-review` at branch finish. Check: both results.

## 4. Hooks, ignores, secrets

- **MAIN-4.1** In: `agent-secrets set|allow`, `git config`, your AI tool's settings files, `.mcp.json`. Do: hand it to the owner. Check: a `TODO` row.
- **MAIN-4.2** In: a check fails. Do: never edit `lefthook.yml`, workflows, `.agent-stack.json` or `.file-size-baseline` to pass it. Check: they are not in the diff.
- **MAIN-4.3** In: `agent-secrets run` refused, or an ignore to add (user approval only). Do: DETAIL-4.1, 4.2. Check: theirs.

## 5. Diagrams

- **MAIN-5.1** In: a diagram. Do: no Mermaid, ASCII or PlantUML unless asked; DETAIL-5.1 before drawing or saving. Check: saved in `docs/diagrams/`.

## 6. Reply style

- **MAIN-6.1** In: every reply. Do: follow REPLY-1 to 11. No "Reply contract (agent-stack)" in your instructions: read `REPLY.md` in the kit folder now; another reply style that is on wins where they differ. Check: shape and footer.

## 7. Tokens

- **MAIN-7.1** In: before planning, a subagent, a ship, a check run by hand before, or a goal. Do: load the `token-cost` skill; it beats plugin skills on subagent use. Check: footer `Skills:`.
- **MAIN-7.2** In: independent steps. Do: parallel subagents always, one worktree per writer. Held in the CPU or memory queue: wait; after 10 min send it again, never drop it. Check: each step has a result.
- **MAIN-7.3** In: a request is done and context is over 200k, or a release or `/retro` comes next. Do: offer a fresh session that reads only the state or plan file. Check: offered before the next request starts.
- **MAIN-7.4** In: a plan task is finished. Do: `graphify update .`, only then. Check: exit 0.
- **MAIN-7.5** In: writing project rules. Do: pointers, not content; never import large docs. Check: `agent-token-audit`.

## 8. Lessons and self-improvement

- **MAIN-8.1** In: the same fix failed twice; the user corrected you; a tool, plugin or hook surprised you; a step cost far more than needed (`cost`); a decision too small for an ADR; an approved ignore; a `Lesson candidate:` line. Do: append one entry now, no approval (DETAIL-8.1; a kit or server fix: public repo, no project names or paths). Never fix the rules mid-task. Check: footer `Lesson:`.
- **MAIN-8.2** In: `finishing-a-development-branch` done on gate-hit work, or `agent-lessons status` says so. Do: offer `/retro`; promote by part 4 of the `lesson` skill. Check: inbox emptied into `LOG.md`.

## 9. Owner preferences (delete on a shared server)

- **MAIN-9.1** In: all text. Do: no en or em dashes. Check: none.
- **MAIN-9.2** In: something is unclear. Do: check conversation, attached docs and project, latest internet, then ask; after asking, stop and wait. Check: no guess in the work.
- **MAIN-9.3** In: code in a reply. Do: small change: copyable before and after; more than 2 changes: the full file. Check: it can be pasted.
