# 06. Components, overlaps and deadlock checks

## A. Where each part lives, and when it is on

| Layer | Part | On when |
|---|---|---|
| Server, always | superpowers, ponytail, graphify, diagram-design, i-have-adhd, RTK | always |
| Server, always | grilling, domain-modeling, grill-with-docs, retro, writing-for-agents | always (retro and grill-with-docs only when the user types them) |
| Server, always | deployment-patterns, canary-watch | always (used only for deploy work) |
| Server, default on | icm-architect | used only when asked to build, restructure or map a workspace. `WITH_ICM=0` skips it. |
| Server, always | differential-review, insecure-defaults, supply-chain-risk-auditor | always installed, used only on their trigger (`03-CLAUDE.md` section 1) |
| Server, always | `token-cost` skill, `lean-worker` agent, `agent-token-usage` | skill loads before planning, an Agent call, a ship or a repeated check; the agent only when the main session picks it; the weekly report only with `--token-report` |
| Server, always | `agent-hiccups` + 3 async hooks (`Notification` waits, `StopFailure`, `PermissionDenied`) | hooks only record (no tokens); the scan runs in `agent-lessons status` and in `/retro` (lesson skill `hiccups.md`); hooks off with `WITH_HICCUP_HOOKS=0` |
| Server, always | `agent-cpu-gate` + 2 hooks (`PreToolUse` on `Agent`, `Workflow`, `Bash`; `UserPromptSubmit`) | before every new agent and command: waits in a queue while the server is over 60% CPU (decision 49); a new agent or workflow also waits on low memory (decision 54); the first message of a conversation gets a busy note (decision 51); off with `"AGENT_CPU_MAX": "100"` and `"AGENT_MEM_MAX": "100"` in `settings.json` `env` |
| Server, always | `agent-clean` | only as the last step of `/retro` (lesson skill `cleanup.md`, decision 46); no hook, no timer |
| Server, always | gitleaks, lefthook | lefthook: pre-commit (file size) and commit-msg hooks; gitleaks: on demand |
| Server, always | `Bash` allow rule, Read and Edit deny rules | always. Every Bash command runs with no prompt and no sandbox (decision 31) |
| Server, always | fnox + `agent-secrets` | always installed; used only when a command needs a stored secret |
| Server, always | `agent-repo-access`, `agent-forge` | always installed; used only in repos the owner set up (`~/.config/agent-stack/repos/`) |
| Server, on answer | `forge` CLI (pinned) | only when "private repos" is on (`--private-repos`, saved) |
| Repo | `.claude/settings.json` | not written by the kit (decision 31); an old kit sandbox block is left and reported |
| Server, on demand | opengrep, osv-scanner, zizmor | the agent runs them only to reproduce a scan failure, on security-trigger work, or after editing workflows |
| Repo, always | lefthook.yml, ci.yml (size), security.yml every 3 days (secrets, sast, deps, workflows), `scripts/security-gate.sh`, release-please, Renovate, docs | after `agent-project-init` |
| Server, always | Chromium for Playwright e2e and Playwright MCP (`~/.cache/ms-playwright`; Linux packages with `--install-prereqs`; not on musl). Required: install and verify fail without it; `--no-chromium` (kept) on a server with no web repos | install and update (decisions 40 to 42) |
| Repo, detected | `web`: Playwright + axe tests, `scripts/e2e-push.sh` pre-push (web files only), CI e2e every 3 days, Playwright MCP | web framework or `index.html` |
| Repo, detected | `api`: Schemathesis job | `openapi*` / `swagger*` file |
| Repo, detected | `mobile`: Maestro flow, iOS + Android tokens | `android/`, `ios/`, Flutter, React Native, Expo |
| Repo, detected | `container`: image scan job | `Dockerfile` / `Containerfile` |
| Repo, detected | `brands`: Style Dictionary per brand, tokens job | `brands/<slug>/` other than `_template` |
| Repo, opt-in | `fastlane`, `mobsf`, `context7` | `--with <name>`. fastlane and mobsf also need `mobile`. |

`.agent-stack.json` records the result. The global rules (section 0) tell the agent to use a component's tools only when it is `true`.

## B. Overlaps found, and who owns the job now

| # | Overlap | Resolution |
|---|---|---|
| 1 | superpowers review vs ponytail-review vs differential-review | Quality: superpowers in a plan, ponytail-review ad hoc, never both. Security: differential-review, once per branch, only on a security trigger. Different lens, so no double work. |
| 2 | supply-chain-risk-auditor advisories vs osv-scanner | osv-scanner owns advisories (all ecosystems, CI). The auditor runs only for a new npm, PyPI or Go runtime dependency, and its advisory part is skipped. |
| 3 | ToB `static-analysis` (Semgrep, CodeQL) vs opengrep | Not installed. opengrep owns SAST. Bootstrap refuses to run if it is present. |
| 4 | ToB `semgrep-rule-creator` | Not installed: it calls `semgrep --test`, which is not in this stack. Project rules go in `.opengrep/rules/` via `/retro`. |
| 5 | ToB `gh-cli` | Not installed: its hooks catch WebFetch and curl calls, which would collide with RTK and graphify hooks. |
| 6 | insecure-defaults vs gitleaks vs opengrep | gitleaks: secrets in code. opengrep: code patterns. insecure-defaults: config defaults (fail-open, debug, weak crypto), before the first production deploy and on auth or config changes only. |
| 7 | canary-watch `/browser-qa` (missing) vs Playwright MCP | Playwright MCP does the browser step when `web` is on, with the server Chromium (`--browser chromium`, decision 41). The Playwright CLI is not added: same engine, more tokens here (it broke in the Bash sandbox before decision 31). |
| 8 | Trivy vs osv-scanner for images | osv-scanner scans images too, so Trivy is not added (one tool less, and no `trivy-action` tag risk). |
| 9 | release-please vs manual versions | The agent never edits versions or `CHANGELOG.md`. |
| 10 | Renovate vs agent upgrades | Renovate owns updates. The agent upgrades only when asked or to fix a CI finding. |
| 11 | context7 vs graphify | graphify: this repo's code. context7: third-party library docs, opt-in only. |
| 12 | local hooks vs CI | Local hooks: file size and commit message only. Security scans (gitleaks, SAST, advisories, workflow audit): `security.yml` every 3 days, and `security-gate.sh` before each deploy (decision 39). |
| 13 | ponytail code map vs graphify | graphify owns the code map. `PONYTAIL_MAP=0` (saves ~400 to 600 tok per session). |
| 14 | i-have-adhd full skill vs reply contract | One reply style: compact rules in `MAIN.md`. Full skill only with `ADHD_MODE=full` or `/i-have-adhd`. |
| 15 | graphify nudges vs core rule 2 | Same message twice. Cap at 1 nudge per agent. |
| 16 | lessons vs ADR vs `/retro` vs Claude Code auto memory | Architecture decisions: ADR (domain-modeling). Gotchas and small decisions: lesson inbox. `/retro` is the only place that promotes. Claude Code auto memory is private to one user; project lessons go to the committed inbox so the team and CI-backed checks get them. |
| 17 | icm-architect Build interview vs design gate | Its step 1 is the gate interview, and its approval (migration map or walk test) is the one approval. No brainstorming or grilling on top (`MAIN.md` section 2.8). |
| 18 | icm-architect System map vs graphify | graphify owns code search. A System map is built only when asked ("map this repo"); its inventory uses `graphify extract --code-only`, never graphify hooks inside the map. |
| 19 | ICM `_meta/schema.md` and name collisions vs `GLOSSARY.md`, ADRs (domain-modeling) | In a kit repo the workspace links `GLOSSARY.md` and `docs/adr/`. One home per fact. |
| 20 | ICM `viz.py` graph vs diagram-design | `viz.py` is a link browser, run only when asked. Pictures and architecture diagrams stay with diagram-design. ICM folder trees in contracts are listings, not diagrams. |
| 21 | icm-architect vs writing-for-agents (both touch `AGENTS.md`) | icm-architect owns structure and contracts. writing-for-agents owns pointer wording. Complementary, no double work. |
| 22 | distro packages vs pinned tarballs (gh, Node) | Distro package manager only for missing base tools. gh and Node come as pinned tarballs in `~/.local`, but only when missing: a gh or Node 20+ already on the server is kept. The kit's own Node moves to the pin with `--install-prereqs`. musl uses distro Node (no official musl tarball). |
| 23 | `agent-secrets` vs `fnox mcp` vs 1Password `op run` vs plain `~/.ssh` keys | `agent-secrets` owns secret use: one store (fnox, age now; other fnox backends later), one allowlist, one `run`, SSH keys served by ssh-agent (decision 32). `fnox mcp` is not added: its `get_secret` tool returns values to the model. |
| 24 | Retired by decision 31 (was: sandbox `credentials` vs Read deny rules) | |
| 25 | Retired by decision 31 (was: `agent-guard` vs deny rules) | |
| 26 | graphify CLI vs graphify MCP (same plugin) | The CLI owns code search (core rule 2). The MCP tools are denied: same graph, bigger default answers, fewer lookups. The plugin still starts the server (Claude Code has no global switch for one plugin server). |
| 27 | `agent-forge` (incl. `pr land`) vs `gh` vs `forge` vs a merge skill | `agent-forge` owns PRs and merges in repos set up by `agent-repo-access` (`.claude/rules/forge.md`). It calls `gh` on github.com and `forge` elsewhere, waits for green checks and follows `.merge`. Repos not set up keep plain `gh`. |
| 28 | Credential helpers: `gh auth setup-git` vs `agent-secrets git-credential` | Repo helper (HTTPS push) is local to the repo and resets other helpers first. Dependency helpers are per host in the global config; github.com is skipped when `gh auth setup-git` is on, so they never compete. |
| 29 | `token-cost` skill vs superpowers subagent-driven-development (resume the implementer) and `superpowers:diagnosing-superpowers` | `token-cost` owns agent size, briefs and resume: `MAIN.md` section 7 says it beats plugin skills there (a fix round goes to a fresh agent once the implementer is over 150k). Since decision 44 it also owns what runs in parallel: independent tasks go out together, one worktree per writer, where superpowers runs implementers one by one. superpowers still owns the plan and the reviews. `agent-token-usage` measures first; `diagnosing-superpowers` then explains one session. |
| 30 | `lean-worker` vs general-purpose vs Explore | Explore: read-only search. `lean-worker`: one bounded edit with no MCP tool, skill or subagent. General-purpose: everything else. Reviews stay with the reviewer the plan names. |
| 31 | `agent-hiccups` vs `agent-token-usage` vs upstream `retro` | `agent-token-usage`: token hot spots across sessions (weekly). `agent-hiccups`: hiccups and time lost per session, for the audit. `retro` keeps its 7 environment categories; the kit's `hiccups.md` (lesson skill) runs first in `/retro` and feeds the same inboxes and ladder. |
| 32 | `agent-clean` vs Claude Code `cleanupPeriodDays`, `claude purge` and `claude rm` | `cleanupPeriodDays` (30 days) stays the age limit for what `/retro` did not delete. `claude purge` removes a whole project with its auto memory: never used. `claude rm` drops only a background session's row and worktree: `agent-clean` calls it first, and keeps the session when it refuses. |
| 33 | An own skill vs the same skill in a plugin (seen with a linked `graphify` copy) | The plugin owns it. `agent-token-audit` warns about the second one; it does not remove it. |

## C. Deadlock and interference checks

| # | Risk | Verdict | Why (evidence) | Guard |
|---|---|---|---|---|
| 1 | RTK hook auto-allows a command that a deny rule blocks | Moot | Since decision 31 there are no Bash deny rules: every Bash command is allowed anyway. | |
| 2 | A failing pre-commit hook traps the agent in a loop | Guarded | RTK prints full git output on a failed commit (`git_cmd.rs` Failed branch), so the agent sees the reason. Rule 5 makes it stop and ask after the same finding fails twice. Since decision 31 `--no-verify` is not denied: CI runs the same checks. | C2 |
| 3 | osv-scanner blocks every push because of an old vulnerability unrelated to the task | Avoided | osv runs in `security.yml` every 3 days, not on PRs or in a local hook. Renovate fixes it. | |
| 4 | osv-scanner fails on repos with no lockfile | Avoided | Exit code 128 means "no package sources". CI treats it as a pass. | C3 |
| 5 | Parallel subagents share one Playwright MCP browser profile | Avoided | Playwright MCP docs: a persistent profile works for one client at a time. The generated `.mcp.json` uses `--isolated`. | |
| 6 | Ask rules prompt twice for something superpowers already confirms | Avoided | No ask rules since decision 31: every Bash command runs with no prompt. `main` stays protected on the forge (PR required). | |
| 7 | Deny rules break a skill | Safe | Only Read and Edit deny rules remain (secret and steering files); no installed skill needs them. | |
| 8 | lefthook in superpowers worktrees, and an extra `.gitignore` commit | Fixed | Git hooks live in the shared `.git` dir, so worktrees run the same hooks (tested). superpowers checks `git check-ignore -q .worktrees` before the folder exists. A `.worktrees/` pattern does not match a missing folder, so superpowers would add a line and commit. The initializer writes `.worktrees` (no slash), which matches (tested). | C4 |
| 9 | CI e2e job fails before Playwright is set up | Avoided | The job skips until `playwright.config.*` exists. It runs every 3 days only (decision 40). | |
| 10 | Contract tests run with no staging | Avoided | The job skips until the `STAGING_URL` repo variable is set, and never runs on PRs. | |
| 11 | release-please PRs do not trigger CI | Known limit | GitHub does not trigger workflows from `GITHUB_TOKEN` events. Approve and merge the release PR by hand, or later switch the action to a GitHub App token. | |
| 12 | Token build output drifts from source | Guarded | The `tokens` CI job rebuilds and fails on any diff. | |
| 13 | Read and Edit deny rules seen as a security boundary | Known limit | They stop the Read and Edit tools only. Since decision 31 there is no sandbox: Bash can read keys and tokens, reach any host and write anywhere in `$HOME`. Owner accepted this (2026-12-07). | C12 |
| 14 | `LEFTHOOK=0 git commit ...` skips the hooks | Known limit | Not blocked since decision 31. The `secrets` job in `security.yml` (every 3 days) is the backstop. | |
| 15 | Two interviews: the gate starts grilling (more than 3 files) and icm-architect starts its own Build interview | Avoided | `MAIN.md` section 2.8: the icm-architect interview counts as the gate interview. | E6 |
| 16 | ICM makes `CLAUDE.md` a `@AGENTS.md` pointer; `agent-token-audit` fails any `@import` over 2,000 chars and counts it in the PROJECT budget | Avoided | `MAIN.md` section 2.8: with `.agent-stack.json`, `CLAUDE.md` stays the entry; the workspace keeps its own `AGENTS.md` plus one routing row. Standalone workspaces follow ICM as written. | C11 |
| 17 | icm-architect Restructure moves kit files that rules forbid editing | Avoided | `MAIN.md` section 2.8 lists the files it never moves. ICM itself archives, never deletes, and waits for approval of the migration map. | |
| 18 | `viz.html` loads cytoscape and marked from jsDelivr with no SRI | Known limit | Only on request; not for private material. Scripts themselves are standard-library Python with no network. | |
| 19 | icm-architect has no upstream tags, so Renovate cannot track it | Known limit | Pinned by commit SHA (`ICM_REF`); `fetch_src_sha` checks the fetched HEAD. Bump by hand. | |
| 20 | uv global Python pin (for graphify hooks) clashes with the user's own uv projects | Guarded | Pinned only when uv's default Python is outside `>=3.11.5,<3.15` and `~/.config/uv/.python-version` does not exist. A project `.python-version` still wins over the global pin; a project whose `requires-python` needs 3.15+ must add its own `.python-version`. | `tests/distro.sh` runs the hook with plain `uvx` |
| 21 | Commands outside the sandbox read any file (`git diff --no-index`, `gh api -F x=@file`, a symlink in the repo) | Retired | No sandbox since decision 31. | |
| 22 | Agent rewrites the files that steer unsandboxed commands (`.git/hooks`, `.git/config`, `.claude/settings*.json`, `.mcp.json`, `~/.local/bin`) | Retired | No sandbox since decision 31. | |
| 23 | `agent-secrets run` runs outside the sandbox | Retired | No sandbox since decision 31. | |
| 24 | `cd x && git push` stays sandboxed, so SSH push fails | Retired | No sandbox since decision 31. | |
| 25 | Caches written by sandboxed commands are used later outside it (`~/.npm/_npx` for MCP servers, `~/.cache/ms-playwright`) | Retired | No sandbox since decision 31. | |
| 26 | Playwright MCP (outside the sandbox) cannot reach a dev server started inside it | Retired | No sandbox since decision 31. | |
| 27 | Docker inside the sandbox | Retired | No sandbox since decision 31. | |
| 28 | Auto-update runs bootstrap while a Claude session uses the plugins and settings it changes | Avoided | `agent-stack-update` skips while any `claude` process of the user runs, and tries again the next night. `--verify` warns after 8 days with no good run. | `update.sh` `claude_busy`, `tests/update-test.sh` |
| 29 | Auto-update and `agent-lessons stack-sync` both use the kit clone | Avoided | stack-sync runs from a session, so the update skips then; stack-sync returns to the previous branch; `install.sh` switches to `main` and refuses local changes; the update refuses local commits on `main`. A refused run is logged and retried. | `update.sh`, `lessons.sh` |
| 30 | An agent edits the timer or runner so the nightly run runs its code | Known limit | Deny `Edit(~/.local/bin/**)`, `Edit(~/.config/agent-stack/**)`, `Edit(~/.config/systemd/**)` stop the Edit tool only. Since decision 31 Bash can write there. | `PERM_DENY` |
| 31 | The weekly `agent-token-usage` run rewrites the stack inbox (to mark "seen again") while an agent appends a lesson | Known limit, small | It reads and writes the file in one step, Monday about 04:30; an append in that same moment can be lost | Entries are short; the next week finds the same hot spot again |
| 32 | Weekly cost entries in the stack inbox and the `stack-sync` project guard | Avoided | Weekly entries carry numbers only: no path, command, repo or host. Repo-specific findings (hand runs) stay in the saved report on the server | `tests/token-usage-test.sh` checks no path or command reaches the inbox |
| 33 | Hiccup hooks slow down or block a session | Avoided | The 3 hooks are `async` with a 10 s timeout, print nothing and always exit 0, so they never block or inject text. `PostToolUse` is not hooked (it fires on every call); the transcript scan covers tool errors and slow commands | `tests/settings-merge-test.sh`, `tests/hiccups-test.sh` (bad input exits 0) |
| 34 | The pre-push e2e hook blocks every push, or runs on pushes with no web change | Guarded | `scripts/e2e-push.sh` diffs the push against the pushed branch, or the default branch on a first push, and skips when no web file changed (no lefthook `glob`: on a first push lefthook sees every file). A missing `node_modules` stops with the `npm ci` fix; on musl it skips. A real test failure blocks the push by design. | `tests/e2e-push-test.sh` |
| 35 | The CPU gate holds everything on a server that is always over a limit, also the command that would stop the cause | Guarded | Only CPU holds shell commands; low memory holds new agents, workflows and heavy runs only, so sessions that hold the memory can finish and free it (decision 54; before, a 7.5 GB server jammed at 78% memory). Starts wait; one still held after 10 minutes is not started and the message says: a wait, not an error, send the same call again or end the turn on running background work, never drop the task (decision 51). Look and stop commands (`agent-cpu-gate status`, `ps`, `free`, `top -b`, `kill`, `pkill`) are never held, and background work can be stopped with `TaskStop`. The first message of a conversation is let in with a busy note. Read, Edit and the other tools are never held. The owner raises a limit in `settings.json` `env` from a terminal. Fails open when a value cannot be read | `tests/cpu-gate-test.sh`; `AGENT_CPU_MAX`, `AGENT_MEM_MAX` |
| 36 | Agents sent in one message all pass the gate, then use much CPU together | Reduced | They leave the queue one by one, each after a fresh 2 s sample. The gate still sees only the moment of the start. A resumed agent (`SendMessage`) is not checked, but its commands are. In a container `/proc` shows the whole host | `cpu-gate.sh`; `token-cost` section 3: `agent-cpu-gate run` for heavy runs |
| 37 | The secret-read guard blocks real work (an `echo` or a non-git message that names an existing protected file) | Known limit | It judges existing paths in any command but the metadata and ssh ones (`ls`, `stat`, `test`, `mkdir`, `chmod`, `chown`, `rm`, `touch`, `cd`, `ssh`, `ssh-add`, `ssh-keygen`); `git -m` messages and `>` write targets are skipped, and a file a command uses without printing it passes (`git check-ignore`, `openssl x509`, `curl --cacert`, `--env-file` of `docker compose` and `node`, decision 52). Replay: 2 text-only hits in 2,080 commands. Use `git commit -F <file>`; the refusal names the rule and says to ask the owner when the file is not a secret. Fails open on its own errors | `tests/secret-guard-test.sh`; `AGENT_SECRET_GUARD=0` |
| 38 | `/retro` deletes a session or branch that is still needed | Guarded | Open, current, not audited and recently changed sessions are refused, also when a program they started still runs or a subagent just wrote; so are dirty or busy worktrees and unmerged commits. The remote branch is deleted only while it is still the commit that was checked. A deleted transcript cannot be restored; every removed branch is in `removed.log` with its commit | `clean.py`, `tests/clean-test.sh` |
| 39 | Deleting a session hides whether a promoted `cost` rule helped | Known limit | Owner choice (decision 46). `agent-hiccups` keeps its audit rows; `agent-token-usage` counts only transcripts that still exist | weekly report before a large clean up |
| 40 | A full pass over many sessions fills the main context or the CPU | Guarded | Sessions go to read-only subagents, about 5 each; the CPU gate limits how many start; what is refused is listed as left, not skipped in silence. The owner can set a limit | `skills/lesson/hiccups.md` parts 1 and 6, `tests/hiccups-test.sh` |
| 41 | An archived session is deleted, because the server cannot see the archived mark | Guarded | A Desktop session is deleted only after a match in a session list at most 1 hour old; two entries that disagree, or no match, mean it stays and is reported | `hiccup_list.py`, `tests/retro-scope-test.sh`, `tests/clean-test.sh` |
| 42 | Time in the start queue counts as command time in `agent-hiccups` (trigger A8, slow command) | Known limit | The transcript has no mark for hook time. Mark it with `agent-hiccups done <id> --fp A8` | `hiccup_rules.py` |
