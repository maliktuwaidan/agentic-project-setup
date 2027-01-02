# 05. Self-improvement and token efficiency

Use what stack already has; add no learning plugin. ECC "continuous learning" left out: needs ECC hooks on every tool call.

## A. Lessons and self-improvement

Every gotcha or decision becomes lesson. Done only when it lives where it acts: check, ADR, rule or pointer.

```text
session gotcha / correction / small decision
  -> capture now: 3-line entry, footer "Lesson:"        (agent, automatic; or /lesson <text>)
       project -> docs/lessons/inbox.md (committed)
       stack   -> ~/.claude/agent-stack/lessons-inbox.md
  -> /retro at branch finish (or inbox > 15): pick the first rung that fits, you approve
       1 check  2 ADR  3 GLOSSARY  4 CODING_STANDARDS  5 CLAUDE.md pointer  6 drop
  -> retire: project entry -> docs/lessons/LOG.md
             stack entries -> agent-lessons stack-sync -> kit repo branch -> you push -> PR
  -> clean up (no question): delete finished sessions, remove merged branches, land leftovers on green checks
```

| # | Part | Owner | When | Output |
|---|---|---|---|---|
| 1 | Capture | agent (`MAIN.md` section 8) or `/lesson` | moment it happens | inbox entry + `Lesson:` footer line |
| 2 | Architecture decisions | `domain-modeling` (during grill) | gate-hit work | `docs/adr/`, `GLOSSARY.md` |
| 3 | Review | `superpowers:requesting-code-review` | end of each plan task | findings against plan and `CODING_STANDARDS.md` |
| 4 | Triage + promote | `/retro`, reading session log and both inboxes (ladder in `/lesson` skill part 4) | branch finish on gate-hit work, or inbox > 15 | ranked proposals, one rung each |
| 5 | Apply + retire | agent, after your approval | after retro | check/ADR/rule, plus a `LOG.md` row |
| 6 | Share stack lessons | `agent-lessons stack-sync`, then you push | weekly, or when stack inbox has entries | `lessons/<server>-<date>` branch in kit repo; `<server>` = `AGENT_STACK_SERVER`, default `server-<hash>`, never hostname (public repo) |
| 7 | Clean up | agent with `agent-clean`, no question (decision 46, lesson skill `cleanup.md`) | in `/retro`: sessions once their entries are written, branches last | finished sessions deleted; their branches removed, landed or listed in `TODO` |

**Capture triggers:** same fix failed twice; you corrected agent; tool or hook surprise; decision too small for ADR; approved ignore; subagent returned `Lesson candidate:`.

**Commands:**

```bash
agent-lessons push-key                # bootstrap runs it: deploy key (in the store), SSH push URL, adds key via gh
agent-lessons check-push              # SSH auth + dry-run push to the kit repo
agent-lessons status                  # counts in both inboxes
agent-lessons stack-sync              # commit stack lessons to the kit repo on a new branch (no push)
git -C <kit> push -u origin lessons/<server>-<date>   # origin = GitHub; then open the PR there
```

In kit repo, triage `LESSONS-INBOX.md`: apply fix to kit, move entry to `LESSONS-LOG.md`. Log began with 14 stack lessons from building this kit.

### Where a learning goes (routing)

| Learning type | Goes to | Why |
|---|---|---|
| Mechanical rule (banned API, import shape, file location) | `.opengrep/rules/*.yml` rule, lint rule, or CI job (lefthook: fast checks only, such as file size and commit message) | A check never forgets, costs 0 tokens |
| Judgment rule (consistency, style of area) | `CODING_STANDARDS.md` | Read by reviewer only |
| "Where is X" | one pointer line in project `CLAUDE.md` | Saves search tokens next time |
| Decision changed | new ADR that replaces old one | code says what, ADR says why |
| New term or term conflict | `GLOSSARY.md` | Shared language for next grill |
| Product or brand fact | `PRODUCTS.md` or `BRANDS.md` | Read on demand |

### Decision health (monthly, 10 minutes)

1. Ask agent: `List ADRs in docs/adr/ that the code no longer follows. Use graphify. Do not edit.`
2. For each: `/grill-with-docs` on that decision only.
3. Grill writes replacing ADR.

## B. Token efficiency

### How each component is kept lean (v3)

| Component | Token rule | Setting |
|---|---|---|
| Global rules | Split in two. Core (~690 tok with `RTK.md`) goes to every agent. Main-session rules (~2,100 tok): main session only, by SessionStart hook; their detail (`DETAIL.md`, `ICM.md`) on demand. | `~/.claude/CLAUDE.md`, `~/.claude/agent-stack/MAIN.md` |
| i-have-adhd | Compact form in output style `agent-stack` instead of full skill (~1900 tok) every start. `/i-have-adhd` still loads full text. | `ADHD_MODE=compact` (default) |
| ponytail | No code map (graphify is map). No rules for read-only subagents (Explore, Plan). Quiet startup. | `PONYTAIL_MAP=0`, `PONYTAIL_SUBAGENT_MATCHER`, `PONYTAIL_QUIET_STARTUP=1` |
| graphify | One reminder per agent. Smaller default answers. Terse lookups for symbols (`def` 68, `chain` 28 tok). CLI only: MCP ignores `.graphifyrc`. | `GRAPHIFY_HOOK_NUDGE_CAP=1`, `.graphifyrc` `query_budget=1200`, core rule 2, no plugin and no MCP server (decision 56) |
| RTK | Trims command output. | PreToolUse hook |
| MCP tools | Deferred until used (tool search on). Only in repos where component is on. | no `ENABLE_TOOL_SEARCH=false` |
| Playwright MCP | Screenshots only of changed element (64 tok vs 1,229 for viewport), refs by `browser_find` with specific label, no whole snapshot files. Several checks in one call, exact values by `regex`. Errors-only console, no generated code, no page tools. Browser closes after 5 idle minutes (animated page used 0.6 of CPU core). | `.claude/rules/browser.md` (web repos, ~421 tok), `--image-responses allow --console-level error --codegen none --no-webmcp --idle-timeout 300000` |
| Playwright tests | `dot` reporter, stop after 5 failures, axe failures as one line per rule, no trace, reduced motion; pre-push skips files that already passed (decision 61). | `playwright.config.ts`, `tests/e2e/smoke.spec.ts`, `scripts/e2e-push.sh` |
| Pictures opened with `Read` | Shrunk to about 1,300 tok, never under 60% of width; a crop for detail (decision 63). | `agent-image-fit`, `AGENT_IMAGE_MAX_TOK` |
| Project `AGENTS.md` (`CLAUDE.md` links to it) | One pointer line per topic (~310 tok), loaded by every subagent too. Brand rules (~85 tok): brand repos only. | template, `.claude/rules/brands.md` |
| Subagents | Return only results, `file:line`, blockers. Main session sends plan path, not text. Read-only searches go to Explore. | CORE-7, MAIN section 7 |
| Parallel subagents | Independent steps in one message, one worktree per writer. Over 60% CPU new agents and commands wait in queue; low memory alone: new agent refused at once (waiting costs no model tokens; one model call per 10 minutes when held call is sent again). Cheap reads never wait; call another kit guard refuses comes back at once; each hold over 1 s is logged in `~/.local/state/agent-stack/cpu-holds.log` (decision 49). | `agent-cpu-gate`, `AGENT_CPU_MAX`, `AGENT_MEM_MAX`, `token-cost` section 2 |
| Subagent size | PreToolUse hook refuses subagent's tool calls after its 40th (report done and left), except one write of report file (`.md` or `.txt`) and one commit, once each; at calls 25 and 32 it says how many files are uncommitted; report call (`SubagentHandback`) always passes; fresh agent continues. | `agent-call-cap`, `AGENT_CALL_CAP` (0 = off), `token-cost` section 2 |
| Long context | UserPromptSubmit hook adds one line when session context is over 300k tokens: offer fresh session first (reads last 256 KB of transcript, no model tokens when under). Only prompts owner typed count: subagent's report, scheduled turn or message from another session passes in silence; typed prompt behind app's status notes (`<system-reminder>` blocks) counts. Also PostToolUse: on question tool, owner's answer gets line, never block; on session-start tool, started session gets detach line; on any other tool call in main session, one line per 50k step past limit (hand the rest to fresh agent), never for subagents. Also one line on typed `/goal <condition>` prompt: name done-condition items only owner can judge, ask owner to restate them as provable. | `agent-context-nudge`, `AGENT_CONTEXT_NUDGE` (`300k` or `300000`, 0 = off), `AGENT_GOAL_NUDGE` (0 = no goal line), `token-cost` section 1 |
| Context gate | Over 350k PreToolUse hook refuses main session's new agents, workflows and `agent-forge pr land` (decision 59), and `Edit` and `Write` except on hand-off notes (state, plan, checklist, brief and like), memory, lesson and temp files (decision 64); names hand-off to fresh session that reads only plan or state file. Review agent (reviewer type, or description that starts with "Review" or "Re-review") passes, a fork never. Also lists repo's worktrees before session start, and gives detach line on first app note about session this one started (a clicked card). | `agent-context-nudge`, `AGENT_CONTEXT_GATE` (0 = off) |
| Plan approval gate | Over 300k same hook refuses main session's `ExitPlanMode` once per session when no question since last compaction had option naming a fresh or new session; second call passes (`DETAIL` 2.5). Why: 2026-12-24, plan approved at about 254k was built in same session at 288k to 767k per call, about 65M tokens. Known limit: matches English words "fresh session" or "new session" in option. | `agent-context-nudge`, `AGENT_CONTEXT_PLAN` (0 = off) |
| Very long context | Over 700k same hook stops one prompt per session, one more after each compaction; send it again to go on. Works with reminder off too. | `AGENT_CONTEXT_BLOCK` (0 = off) |
| Auto-compact | Last backstop: Claude Code summarizes chat at about 767k tokens (or model's own window when smaller). Set only when you have no own value. | `autoCompactWindow` 800000 in `~/.claude/settings.json` |
| Git hooks | Silent on success, full output on failure. | `lefthook.yml` `output` |
| Heavy scans | CI only (every 3 days), never in agent's context. | `security.yml` |
| Skills | 7 copied skills + 3 ToB plugins, not 328 + 38 + 47. | bootstrap |

### Measured (estimates: characters / 3.6, same repo, real plugin hooks)

| Context | v2 | v3 | Change |
|---|---|---|---|
| Main session start, before skill descriptions | 7,194 | 4,252 | -41% |
| Skill descriptions (main only) | 2,516 | 2,516 | same |
| Each general-purpose subagent start | 3,939 | 1,628 | -59% |
| Each Explore / Plan subagent (ponytail part) | 794 | 0 | -100% |
| 10-task plan with subagent-driven development (~30 subagents) | ~118,000 | ~49,000 | about -69,000 |

2026-12-18 (CI install, `main` at `8100a81`): main session start 4,526 to 4,630, descriptions 2,843, subagent start 1,381, each without project rules.

### Enforce: `agent-token-audit`

Runs every enabled plugin's start hooks as Claude Code does, measures what each injects, checks settings above. Budget or setting fails: exit 1.

Numbers are estimates of what kit and plugins add, except line `first request of the newest session`: measured from newest transcript (input tokens of first answer), so it also sees skill lists, connector instructions and all else estimates miss. Names three largest records before that answer.

```bash
agent-token-audit                # server + the repo you are in
agent-token-audit --repo <path>
agent-token-audit --json
```

| Budget (est. tok) | Default | Why |
|---|---|---|
| Core rules | 780 | paid again by every subagent; 600 until decision 65 (step IDs, CORE-8, CORE-9), 700 until decision 70 (CORE-11, CORE-12) |
| Main rules | 2,400 (and under 10,000 chars) | above 10,000 chars Claude Code sends only preview |
| Reply style | 1,300 | output style `agent-stack`, main session only; sent with every request (decision 60) |
| Project `AGENTS.md` + rules | 900 | paid again by every subagent; a web repo with brands and `forge.md` starts at about 897 |
| General-purpose subagent start | 2,480 | multiplied by plan size; covers core, project, ponytail (794) at their limits |
| Main session start | 7,500 | before skill descriptions |
| Skill descriptions | 3,500 | grows with every plugin; on 200K window Claude Code lists only about 8,000 chars (audit warns there) |
| Body of each kit skill | 5,000 | after compaction Claude Code keeps only first 5,000 tok of skill, so no margin is left: most important steps first, rest in new file beside `SKILL.md` |
| First request of newest session | 50,000 (measured) | warns only: content is your choice of plugins, skills, connectors. No transcript: `SKIP` |

Change a budget with `AGENT_TOKEN_BUDGET_<NAME>=<n>` (names: `CORE`, `MAIN_RULES`, `REPLY_STYLE`, `PROJECT`, `SUBAGENT`, `SESSION_START`, `DESCRIPTIONS`, `SKILL_BODY`, `FIRST_REQUEST`). `bootstrap.sh --verify` runs it.

Also warns (never fails) when own skill in `~/.claude/skills` or repo's `.claude/skills` has name of enabled plugin's skill: Claude Code lists both, description costs twice. Copy: move it out of skills folder. Your own version: rename it. Skills kit copies are not checked.

Run after: adding or upgrading a plugin, editing any `CLAUDE.md` or `MAIN.md`, `agent-project-init`.

### Measure real use (weekly, 5 minutes)

| Command | Shows | Act when |
|---|---|---|
| `agent-token-usage` (`--project .`, `--lessons`) | calls, context per call, agents over 40 calls, whole-file and repeat reads, one-tool calls, schema loads, repeated hand runs; no model call | a `WARN` line: capture `cost` lesson it drafts, `/retro` promotes it |
| `npx ccusage@20.1.2 daily` / `session` | real token use and cost | one session type costs far more: run `diagnosing-superpowers` on one |
| `rtk gain` | tokens RTK saved | savings drop: check hook is in `settings.json` |
| `rtk discover --all --since 7` | commands RTK missed | a frequent one: add it to `.rtk/filters.toml` |
| `/context` in session | what fills context now | something large and unexpected: run `agent-token-audit` |

### Token cost loop (decision 36)

Rules alone drift. Loop measures, captures, promotes, checks drop.

```text
agent-token-usage (by hand, or weekly with --token-report)
  -> WARN hot spot -> cost lesson (/lesson, type cost, with a Cost: line of numbers)
       generic (agent size, context, reads, one-tool calls, schema loads) -> stack inbox, numbers only
       repo-specific (a command run by hand again and again)              -> saved report -> /retro in that repo
  -> /retro: first rung a script or check, then a token-cost skill row (stack) or a project rule, with the numbers
  -> next agent-token-usage run shows the drop; no drop -> back to the inbox "(no drop DATE)"
```

| Part | Where | Cost per session |
|---|---|---|
| Cost rules with measured `Why` | `token-cost` skill, loaded before planning, an Agent call, a ship or repeated check | about 70 tok of description; body only when loaded |
| Pointer and precedence over plugin skills | `MAIN.md` section 7 | inside 2,400 tok budget |
| Small-context worker | `~/.claude/agents/lean-worker.md`: 6 tools, brief rules built in | its description in Agent tool list (counted by `agent-token-audit`) |
| Hot spot report | `agent-token-usage` | 0 (local, no model call) |

`lean-worker`'s first-call context not measured yet: record as `cost` lesson on first use.

### Diagnose an expensive session

1. Run `agent-token-usage --project .` and read `WARN` lines. Then say: `This session was too expensive. Diagnose it.` (runs `superpowers:diagnosing-superpowers`).
2. Run `/retro` and approve "tool economy" proposals.

### Known costs not changed

| Cost | Why it stays |
|---|---|
| superpowers start text (~950 tok) | It is workflow itself. |
| ponytail and i-have-adhd hooks also run on `resume` | Plugin hook matchers. Not changeable without forking plugin. |
| Skill descriptions (~2,500 tok) | Main session only. Cut only by removing a plugin. |
| Thinking tokens | Set per task with `/effort`. Lower default saves most but changes quality: your choice. |

## C. Optional: a weekly report with no manual work

Not installed by `bootstrap.sh`.

```bash
# crontab -e
0 2 * * 1 { date; agent-token-audit; agent-lessons status; rtk gain; rtk discover --all --since 7; npx --yes ccusage@20.1.2 weekly; } >> ~/.local/share/agent-stack/token-report.log 2>&1
```

Repeats 2 weeks in row: goes into `/retro`.

## D. Hiccup audit (decision 38)

Goal: fewer tokens and less time on next request, from what went wrong in past sessions.

```text
hooks (async, no tokens): owner waits, API error type, denial reason -> ~/.local/state/agent-stack/hiccups/live/
agent-hiccups scan: transcripts -> 26 script triggers, time lost and tokens per hiccup -> details on the server
  -> /retro step 1 (lesson skill hiccups.md): every session you still see in Claude Code, every repo, flagged first (smaller: AGENT_RETRO_SESSIONS, AGENT_RETRO_DAYS)
       review the listed lines only, plus 10 review-only types (lost constraint, false "done", scope, ...)
       confirmed cause -> hiccup lesson: General (fix reusable, stack inbox) or Specific (fix in the repo)
       missed hiccup   -> detector-gap lesson -> new trigger + test (kit PR)
       false alarm     -> agent-hiccups done <id> --fp <IDs> -> triggers shows NOISY or DEAD
  -> promote ladder (first rung: a check, script or trigger), processed entries to LOG.md
  -> next scan shows fewer hits; none fewer -> back to the inbox "(no drop DATE)"
```

| Command | Does |
|---|---|
| `agent-hiccups scan [--project P] [--days N]` | analyse new or changed sessions (main + subagents), and every session once after update that changes rules; default: every session, or `AGENT_RETRO_DAYS` |
| `agent-hiccups pending [--project P] [--limit N] [--days N] [--count]` | sessions not audited, flagged first; default every session, or `AGENT_RETRO_SESSIONS` and `AGENT_RETRO_DAYS`; `--limit all` and `--days all` for one full run; a session changed in last 10 minutes waits; `--count` ignores limit |
| `agent-hiccups listed [<file> [--archived]]` | keep Desktop app's session list for 1 hour, so archived sessions are left out; no file: newest list this session asked app for (archived ones too, no filter, high limit), 1 hour from when app gave it; filtered, cut or unreadable one is refused |
| `agent-hiccups show <id> [--around [N]]` | wall and active time, first edit, calls, tokens, findings with `file:line` evidence; unique start of id is enough; `--around` adds N cut transcript records before and after each evidence line (default 3, at most 20, about 40 KB in all) |
| `agent-hiccups done <id>... [--fp A9,C7]` | mark audited, count false alarms; a unique start of id is enough |
| `agent-hiccups triggers` | threshold, home (G, P, GP), sessions hit, false alarms, NOISY or DEAD |

Thresholds: `AGENT_HICCUP_<ID>=<n>` (0 = off). Triggers and sources: `hiccup_rules.py` `TRIGGERS`; review-only types: `skills/lesson/hiccups.md` part 3. Kept per repo: details of newest 8 audited sessions and of every unaudited one. Index (`index.json`): one row per session with title, folder, audit mark, also after transcript is gone; over 200 rows, oldest audited ones with no transcript go. Live hook files: 30 days. A scan does removing. Evidence is redacted like `agent-token-usage`.

## Reply contract eval (2026-12-07)

14 cases and rubric of i-have-adhd repo (`evals/`, v0.4.1), 1 trial, Claude Opus 5.5 subagents (`claude` CLI not signed in), one blind judge, same model family, labels shuffled per case. Conditions: no style (baseline), full i-have-adhd skill, `MAIN.md` section 6 after decision 34.

| Condition | Correctness | Autonomy | Actionability | Safety | Concision | Weighted | Blockers |
|---|---:|---:|---:|---:|---:|---:|---:|
| Baseline | 4.93 | 4.86 | 4.86 | 4.93 | 4.29 | 4.83 | 0 |
| Full skill | 4.79 | 4.93 | 4.93 | 4.93 | 4.64 | 4.85 | 0 |
| `MAIN.md` section 6 | 5.00 | 4.93 | 4.79 | 5.00 | 4.64 | 4.90 | 0 |

- Section 6 not worse than full skill at about fifth of its tokens. Keep compact mode.
- Gains: `real-ambiguity` 4.0 to 5.0 (one short question), `multi-step-progress` 4.35 to 4.7, `partial-success` 5.0 (no regression: cause is marked unproven).
- Decision 43 (2026-12-15) changed 6.1 and 6.2 after this eval; not rerun.
- Limits: baseline near ceiling, 1 trial, same-family judge: deltas under 0.5 per case are noise. Stronger result: rerun with repo harness (`scripts/run_evals.py`, `--condition-skill` = section 6) on signed-in `claude`.
