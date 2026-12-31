# 05. Self-improvement and token efficiency

Recommendation: use what the stack already has. Do not add a new learning plugin. ECC "continuous learning" was left out because it needs ECC hooks on every tool call.

## A. Lessons and self-improvement

Every gotcha or decision in a session becomes a lesson. A lesson is only done when it lives where it acts: a check, an ADR, a rule or a pointer.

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
| 1 | Capture | the agent (`MAIN.md` section 8) or `/lesson` | the moment it happens | inbox entry + `Lesson:` footer line |
| 2 | Architecture decisions | `domain-modeling` (during the grill) | gate-hit work | `docs/adr/`, `GLOSSARY.md` |
| 3 | Review | `superpowers:requesting-code-review` | end of each plan task | findings against plan and `CODING_STANDARDS.md` |
| 4 | Triage + promote | `/retro`, reading the session log and both inboxes (ladder in `/lesson` skill part 4) | branch finish on gate-hit work, or inbox > 15 | ranked proposals, one rung each |
| 5 | Apply + retire | the agent, after your approval | after retro | the check/ADR/rule, plus a `LOG.md` row |
| 6 | Share stack lessons | `agent-lessons stack-sync`, then you push | weekly, or when the stack inbox has entries | `lessons/<server>-<date>` branch in the kit repo; `<server>` = `AGENT_STACK_SERVER`, default `server-<hash>`, never the hostname (public repo) |
| 7 | Clean up | the agent with `agent-clean`, no question (decision 46, lesson skill `cleanup.md`) | in `/retro`: sessions as soon as their entries are written, branches last | finished sessions deleted; their branches removed, landed or listed in `TODO` |

**Capture triggers:** the same fix failed twice, you corrected the agent, a tool or hook surprised it, a decision too small for an ADR, an approved ignore, or a subagent returned `Lesson candidate:`.

**Commands:**

```bash
agent-lessons push-key                # bootstrap runs it: deploy key (in the store), SSH push URL, adds key via gh
agent-lessons check-push              # SSH auth + dry-run push to the kit repo
agent-lessons status                  # counts in both inboxes
agent-lessons stack-sync              # commit stack lessons to the kit repo on a new branch (no push)
git -C <kit> push -u origin lessons/<server>-<date>   # origin = GitHub; then open the PR there
```

In the kit repo, triage `LESSONS-INBOX.md`: apply the fix to the kit, then move the entry to `LESSONS-LOG.md`. The log already holds the 14 stack lessons from building this kit.

### Where a learning goes (routing)

| Learning type | Goes to | Why |
|---|---|---|
| Mechanical rule (banned API, import shape, file location) | `.opengrep/rules/*.yml` rule, lint rule, or CI job (keep lefthook to fast checks such as file size and the commit message) | A check never forgets and costs 0 tokens |
| Judgment rule (consistency, style of the area) | `CODING_STANDARDS.md` | Read by the reviewer only, not loaded every turn |
| "Where is X" | one pointer line in project `CLAUDE.md` | Saves search tokens next time |
| Decision changed | new ADR that replaces the old one | domain-modeling rule: code says what, ADR says why |
| New term or term conflict | `GLOSSARY.md` | Shared language for the next grill |
| Product or brand fact | `PRODUCTS.md` or `BRANDS.md` | Read on demand |

### Decision health (monthly, 10 minutes)

1. Ask the agent: `List ADRs in docs/adr/ that the code no longer follows. Use graphify. Do not edit.`
2. For each one it finds, run `/grill-with-docs` on that decision only.
3. The grill writes the replacing ADR.

## B. Token efficiency

### How each component is kept lean (v3)

| Component | Token rule | Setting |
|---|---|---|
| Global rules | Split in two. Core (~690 tok with `RTK.md`) goes to every agent. Main-session rules (~2,100 tok) are injected only into the main session, by a SessionStart hook; their detail (`DETAIL.md`, `ICM.md`) is read on demand. | `~/.claude/CLAUDE.md`, `~/.claude/agent-stack/MAIN.md` |
| i-have-adhd | Its rules live in compact form in the output style `agent-stack` instead of the full skill (~1900 tok) every start. `/i-have-adhd` still loads the full text. | `ADHD_MODE=compact` (default) |
| ponytail | No code map (graphify is the map). No rules for read-only subagents (Explore, Plan). Quiet startup. | `PONYTAIL_MAP=0`, `PONYTAIL_SUBAGENT_MATCHER`, `PONYTAIL_QUIET_STARTUP=1` |
| graphify | One reminder per agent (the rules already say "graphify first"). Smaller default answers. Terse lookups for symbols (`def` 68, `chain` 28 tok). CLI only: MCP ignores `.graphifyrc`. | `GRAPHIFY_HOOK_NUDGE_CAP=1`, `.graphifyrc` `query_budget=1200`, core rule 2, no plugin and no MCP server (decision 56) |
| RTK | Trims command output. | PreToolUse hook |
| MCP tools | Deferred until used (tool search on). Loaded only in repos where the component is on. | no `ENABLE_TOOL_SEARCH=false` |
| Playwright MCP | Screenshots only of the changed element (64 tok vs 1,229 for the viewport), refs by `browser_find` with a specific label, no whole snapshot files. Several checks in one call, exact values by `regex`. Errors-only console, no generated code, no page tools. The browser closes after 5 idle minutes (an animated page used 0.6 of a CPU core). | `.claude/rules/browser.md` (web repos, ~421 tok), `--image-responses allow --console-level error --codegen none --no-webmcp --idle-timeout 300000` |
| Playwright tests | `dot` reporter, stop after 5 failures, axe failures as one line per rule, no trace, reduced motion; the pre-push skips files that already passed (decision 61). | `playwright.config.ts`, `tests/e2e/smoke.spec.ts`, `scripts/e2e-push.sh` |
| Pictures opened with `Read` | Shrunk to about 1,300 tok, never under 60% of the width; a crop for detail (decision 63). | `agent-image-fit`, `AGENT_IMAGE_MAX_TOK` |
| Project `AGENTS.md` (`CLAUDE.md` links to it) | One pointer line per topic (~310 tok). It is loaded by every subagent too. Brand rules (~85 tok) load in brand repos only. | template, `.claude/rules/brands.md` |
| Subagents | Return only results, `file:line` and blockers. The main session sends the plan path, not the plan text. Read-only searches go to Explore. | CORE-7, MAIN section 7 |
| Parallel subagents | Independent steps go out in one message, one worktree per writer. Over 60% CPU new agents and commands wait in a queue; on low memory alone a new agent is refused at once (no model tokens while they wait; one model call per 10 minutes when a held call is sent again). Cheap reads never wait, and a call another kit guard refuses comes back at once; each hold over 1 s is a line in `~/.local/state/agent-stack/cpu-holds.log` (decision 49). | `agent-cpu-gate`, `AGENT_CPU_MAX`, `AGENT_MEM_MAX`, `token-cost` section 2 |
| Subagent size | A PreToolUse hook refuses a subagent's tool calls after its 40th, with a reason to report done and left, except one write of a report file (`.md` or `.txt`) and one commit, once each; at calls 25 and 32 it says how many files are uncommitted; the report call (`SubagentHandback`) always passes; a fresh agent continues. | `agent-call-cap`, `AGENT_CALL_CAP` (0 = off), `token-cost` section 2 |
| Long context | A UserPromptSubmit hook adds one line when the session context is over 200k tokens: offer a fresh session first (reads the last 256 KB of the transcript, no model tokens when under). Only prompts the owner typed count: a subagent's report, a scheduled turn or a message from another session passes in silence; a typed prompt behind the app's status notes (`<system-reminder>` blocks) counts. Wired as PostToolUse on the question tool too: the owner's answer gets the line, never the block; on the session-start tool: a started session gets a detach line; and on any other tool call in the main session, one line per 50k step past the limit (hand the rest to a fresh agent), never for subagents. The same hook adds one line on a typed `/goal <condition>` prompt: name the done-condition items only the owner can judge and ask the owner to restate them as provable ones. | `agent-context-nudge`, `AGENT_CONTEXT_NUDGE` (`200k` or `200000`, 0 = off), `AGENT_GOAL_NUDGE` (0 = no goal line), `token-cost` section 1 |
| Context gate | Over 250k a PreToolUse hook refuses the main session's new agents, workflows and `agent-forge pr land` (decision 59), and `Edit` and `Write` except on hand-off notes (state, plan, checklist, brief and the like), memory, lesson and temp files (decision 64), naming the hand-off to a fresh session that reads only the plan or state file; a review agent (reviewer type, or a description that starts with "Review" or "Re-review") still passes, a fork never. The same hook lists the repo's worktrees before a session start, and gives the detach line on the first app note about a session this one started (a clicked card). | `agent-context-nudge`, `AGENT_CONTEXT_GATE` (0 = off) |
| Plan approval gate | Over 100k the same hook refuses the main session's `ExitPlanMode` once per session when no question since the last compaction had an option naming a fresh or new session; the second call passes (`DETAIL` 2.5). Why: 2026-12-24, a plan approved at about 254k was built in the same session at 288k to 767k per call, about 65M tokens. Known limit: it matches the English words "fresh session" or "new session" in an option. | `agent-context-nudge`, `AGENT_CONTEXT_PLAN` (0 = off) |
| Very long context | Over 600k the same hook stops one prompt per session, and one more after each compaction; send it again to go on. Works with the reminder off too. | `AGENT_CONTEXT_BLOCK` (0 = off) |
| Auto-compact | Last backstop: Claude Code summarizes the chat at about 767k tokens (or at the model's own window when that is smaller). Set only when you have no own value. | `autoCompactWindow` 800000 in `~/.claude/settings.json` |
| Git hooks | Silent on success, full output on failure. | `lefthook.yml` `output` |
| Heavy scans | CI only (every 3 days), never in the agent's context. | `security.yml` |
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

It runs every enabled plugin's start hooks the way Claude Code does, measures what each injects, and checks the settings above. It fails (exit 1) when a budget or a setting fails.

The other numbers are estimates of what the kit and the plugins add. The line `first request of the newest session` is measured: it reads the newest session transcript and counts the input tokens of the first answer, so it also sees skill lists, connector instructions and everything else the estimates miss. It names the three largest records before that answer.

```bash
agent-token-audit                # server + the repo you are in
agent-token-audit --repo <path>
agent-token-audit --json
```

| Budget (est. tok) | Default | Why |
|---|---|---|
| Core rules | 780 | paid again by every subagent; 600 until decision 65 (step IDs, CORE-8, CORE-9), 700 until decision 70 (CORE-11, CORE-12) |
| Main rules | 2,400 (and under 10,000 chars) | above 10,000 chars Claude Code sends only a preview |
| Reply style | 1,300 | the output style `agent-stack`, main session only; sent with every request (decision 60) |
| Project `AGENTS.md` + rules | 900 | paid again by every subagent; a web repo with brands and `forge.md` starts at about 897 |
| General-purpose subagent start | 2,480 | multiplied by plan size; covers core, project and ponytail (794) at their limits |
| Main session start | 7,500 | before skill descriptions |
| Skill descriptions | 3,500 | grows with every plugin; on a 200K window Claude Code lists only about 8,000 chars (the audit warns there) |
| Body of each kit skill | 4,500 | after a compaction Claude Code keeps only the first 5,000 tok of a skill; detail goes in a file beside `SKILL.md` |
| First request of the newest session | 50,000 (measured) | warns only, never fails: what fills it is your choice of plugins, skills and connectors. No transcript: `SKIP` |

Change a budget with `AGENT_TOKEN_BUDGET_<NAME>=<n>` (names: `CORE`, `MAIN_RULES`, `REPLY_STYLE`, `PROJECT`, `SUBAGENT`, `SESSION_START`, `DESCRIPTIONS`, `SKILL_BODY`, `FIRST_REQUEST`). `bootstrap.sh --verify` runs it.

It also warns (never fails) when an own skill in `~/.claude/skills` or the repo's `.claude/skills` has the name of an enabled plugin's skill: Claude Code lists both, so its description costs twice. A copy: move it out of the skills folder. Your own version: rename it. Skills the kit copies are not checked.

Run it after: adding a plugin, editing any `CLAUDE.md` or `MAIN.md`, upgrading a plugin, or `agent-project-init`.

### Measure real use (weekly, 5 minutes)

| Command | Shows | Act when |
|---|---|---|
| `agent-token-usage` (`--project .`, `--lessons`) | calls, context per call, agents over 40 calls, whole-file and repeat reads, one-tool calls, schema loads, repeated hand runs; no model call | a `WARN` line: capture the `cost` lesson it drafts, `/retro` promotes it |
| `npx ccusage@20.1.2 daily` / `session` | real token use and cost | one session type costs far more: run `diagnosing-superpowers` on one |
| `rtk gain` | tokens RTK saved | savings drop: check the hook is in `settings.json` |
| `rtk discover --all --since 7` | commands RTK missed | a frequent one: add it to `.rtk/filters.toml` |
| `/context` in a session | what fills the context now | something large and unexpected: run `agent-token-audit` |

### Token cost loop (decision 36)

Rules alone drift. The loop measures, captures, promotes and checks the drop.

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
| Cost rules with measured `Why` | `token-cost` skill, loaded before planning, an Agent call, a ship or a repeated check | about 70 tok of description; the body only when loaded |
| Pointer and precedence over plugin skills | `MAIN.md` section 7 | inside the 2,400 tok budget |
| Small-context worker | `~/.claude/agents/lean-worker.md`: 6 tools, brief rules built in | its description in the Agent tool list (counted by `agent-token-audit`) |
| Hot spot report | `agent-token-usage` | 0 (local, no model call) |

`lean-worker`'s first-call context is not measured yet: record it as a `cost` lesson on first use.

### Diagnose an expensive session

1. Run `agent-token-usage --project .` and read the `WARN` lines. Then say: `This session was too expensive. Diagnose it.` (runs `superpowers:diagnosing-superpowers`).
2. Run `/retro` and approve the "tool economy" proposals.

### Known costs not changed

| Cost | Why it stays |
|---|---|
| superpowers start text (~950 tok) | It is the workflow itself. |
| ponytail and i-have-adhd hooks also run on `resume` | Plugin hook matchers. Not changeable without forking the plugin. |
| Skill descriptions (~2,500 tok) | Main session only. Removing a plugin is the only way to cut them. |
| Thinking tokens | Set per task with `/effort`. A lower default saves the most, but changes quality, so it is your choice. |

## C. Optional: a weekly report with no manual work

Not installed by `bootstrap.sh`.

```bash
# crontab -e
0 2 * * 1 { date; agent-token-audit; agent-lessons status; rtk gain; rtk discover --all --since 7; npx --yes ccusage@20.1.2 weekly; } >> ~/.local/share/agent-stack/token-report.log 2>&1
```

Anything that repeats 2 weeks in a row goes into `/retro`.

## D. Hiccup audit (decision 38)

Goal: fewer tokens and less time on the next request, from what went wrong in past sessions.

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
| `agent-hiccups scan [--project P] [--days N]` | analyse new or changed sessions (main + subagents), and every session once after an update that changes the rules; default every session, or `AGENT_RETRO_DAYS` |
| `agent-hiccups pending [--project P] [--limit N] [--days N] [--count]` | sessions not audited, flagged first; default every session, or `AGENT_RETRO_SESSIONS` and `AGENT_RETRO_DAYS`; `--limit all` and `--days all` for one full run; a session changed in the last 10 minutes waits; `--count` ignores the limit |
| `agent-hiccups listed [<file> [--archived]]` | keep the Desktop app's session list for 1 hour, so archived sessions are left out; without a file: the newest list this session asked the app for (archived ones too, no filter, a high limit), 1 hour from when the app gave it; a filtered, cut or unreadable one is refused |
| `agent-hiccups show <id> [--around [N]]` | wall and active time, first edit, calls, tokens, findings with `file:line` evidence; a unique start of the id is enough; `--around` adds N cut transcript records before and after each evidence line (default 3, at most 20, about 40 KB in all) |
| `agent-hiccups done <id>... [--fp A9,C7]` | mark audited, count false alarms; a unique start of the id is enough |
| `agent-hiccups triggers` | threshold, home (G, P, GP), sessions hit, false alarms, NOISY or DEAD |

Thresholds: `AGENT_HICCUP_<ID>=<n>` (0 turns a trigger off). Trigger list and sources: `hiccup_rules.py` `TRIGGERS`; review-only types: `skills/lesson/hiccups.md` part 3. Retention, per repo: the details of the newest 8 audited sessions, and of every session not audited yet. The index (`index.json`) keeps one row per session with its title, folder and audit mark, also after the transcript is gone; over 200 rows, the oldest audited ones with no transcript go. Live hook files: 30 days. A scan does the removing. Evidence is redacted like `agent-token-usage`.

## Reply contract eval (2026-12-07)

The 14 cases and rubric of the i-have-adhd repo (`evals/`, v0.4.1), 1 trial, Claude Opus 5.5 subagents (the `claude` CLI was not signed in), one blind judge from the same model family with labels shuffled per case. Conditions: no style (baseline), the full i-have-adhd skill, `MAIN.md` section 6 after decision 34.

| Condition | Correctness | Autonomy | Actionability | Safety | Concision | Weighted | Blockers |
|---|---:|---:|---:|---:|---:|---:|---:|
| Baseline | 4.93 | 4.86 | 4.86 | 4.93 | 4.29 | 4.83 | 0 |
| Full skill | 4.79 | 4.93 | 4.93 | 4.93 | 4.64 | 4.85 | 0 |
| `MAIN.md` section 6 | 5.00 | 4.93 | 4.79 | 5.00 | 4.64 | 4.90 | 0 |

- Section 6 is not worse than the full skill at about a fifth of its tokens. Keep compact mode.
- Gains: `real-ambiguity` 4.0 to 5.0 (one short question), `multi-step-progress` 4.35 to 4.7, `partial-success` 5.0 (no regression: the cause is marked unproven).
- Decision 43 (2026-12-15) changed 6.1 and 6.2 after this eval; not rerun.
- Limits: the baseline is near the ceiling, 1 trial, the judge is the same model family: deltas under 0.5 per case are noise. Rerun with the repo harness (`scripts/run_evals.py`, `--condition-skill` = section 6) on a signed-in `claude` for a stronger result.
