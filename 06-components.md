# 06. Components, overlaps and deadlock checks

## A. Where each part lives, and when it is on

| Layer | Part | On when |
|---|---|---|
| Server, always | superpowers, ponytail, graphify, diagram-design, i-have-adhd, RTK | always |
| Server, always | grilling, domain-modeling, grill-with-docs, retro, writing-for-agents | always (retro and grill-with-docs only when the user types them) |
| Server, always | deployment-patterns, canary-watch | always (used only for deploy work) |
| Server, default on | icm-architect | used only when asked to build, restructure or map a workspace. `WITH_ICM=0` skips it. |
| Server, always | differential-review, insecure-defaults, supply-chain-risk-auditor | always installed, used only on their trigger (`03-CLAUDE.md` section 1) |
| Server, always | gitleaks, lefthook | always (pre-commit and commit-msg hooks) |
| Server, always | Bash sandbox, `agent-guard` hook, git/gh allow rules | always. Local git and every other command run sandboxed with no prompt; git network commands, `gh`, `agent-secrets`, `agent-lessons` run outside it |
| Server, always | fnox + `agent-secrets` | always installed; used only when a command needs a stored secret |
| Repo, always | `.claude/settings.json` sandbox block | component domains + `.agent-stack.json` `.sandbox.allowedDomains`; denyWrite for `.git/hooks`, `.git/config`, Claude and MCP settings |
| Server, on demand | opengrep, osv-scanner, zizmor | the agent runs them only to reproduce a CI failure, on security-trigger work, or after editing workflows |
| Repo, always | lefthook.yml, ci.yml core jobs (secrets, sast, deps, workflows), release-please, Renovate, docs | after `agent-project-init` |
| Repo, detected | `web`: Playwright + axe tests, e2e job, Playwright MCP | web framework or `index.html` |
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
| 7 | canary-watch `/browser-qa` (missing) vs Playwright MCP | Playwright MCP does the browser step when `web` is on. The Playwright CLI is not added: same engine, more tokens here, and it breaks in the Bash sandbox. |
| 8 | Trivy vs osv-scanner for images | osv-scanner scans images too, so Trivy is not added (one tool less, and no `trivy-action` tag risk). |
| 9 | release-please vs manual versions | The agent never edits versions or `CHANGELOG.md`. |
| 10 | Renovate vs agent upgrades | Renovate owns updates. The agent upgrades only when asked or to fix a CI finding. |
| 11 | context7 vs graphify | graphify: this repo's code. context7: third-party library docs, opt-in only. |
| 12 | local hooks vs CI | Local hooks: only gitleaks and commit message, the two things that cannot be fixed after push. SAST, advisories, workflow audit: CI only. |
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
| 23 | `agent-secrets` vs `fnox mcp` vs 1Password `op run` | `agent-secrets` owns secret use: one store (fnox, age now; other fnox backends later), one allowlist, one `run`. `fnox mcp` is not added: its `get_secret` tool returns values to the model. |
| 24 | Sandbox `credentials` vs `permissions.deny` Read rules | Read deny rules already feed the sandbox `denyRead` list, so credential files are in one place (bootstrap `PERM_DENY`). `sandbox.credentials` is used only for env vars (`deny`). `mask` is not used: it needs the experimental `tlsTerminate`, and nothing inside the sandbox needs a token. |
| 25 | `agent-guard` vs deny rules | Deny rules stay for the plain forms (and feed the sandbox). The hook adds what rules cannot see: leading `VAR=value`, and file arguments of commands that run outside the sandbox. |
| 26 | graphify CLI vs graphify MCP (same plugin) | The CLI owns code search (core rule 2). The MCP tools are denied: same graph, bigger default answers, fewer lookups. The plugin still starts the server (Claude Code has no global switch for one plugin server). |

## C. Deadlock and interference checks

| # | Risk | Verdict | Why (evidence) | Guard |
|---|---|---|---|---|
| 1 | RTK hook auto-allows a command that a deny rule blocks | Safe | RTK checks Claude Code deny rules first and stays silent on a match (`src/hooks/permissions.rs`: Deny passes to native handling). Claude Code docs: PreToolUse hook decisions do not bypass deny or ask rules. | `04-verify.md` C1 |
| 2 | A failing pre-commit hook plus the `--no-verify` deny traps the agent in a loop | Guarded | RTK prints full git output on a failed commit (`git_cmd.rs` Failed branch), so the agent sees the reason. Rule 5 makes it stop and ask after the same finding fails twice. Ignores need approval. | C2 |
| 3 | osv-scanner blocks every push because of an old vulnerability unrelated to the task | Avoided | osv runs in CI, not in a local hook. CI shows it on the PR. Renovate fixes it. | |
| 4 | osv-scanner fails on repos with no lockfile | Avoided | Exit code 128 means "no package sources". CI treats it as a pass. | C3 |
| 5 | Parallel subagents share one Playwright MCP browser profile | Avoided | Playwright MCP docs: a persistent profile works for one client at a time. The generated `.mcp.json` uses `--isolated`. | |
| 6 | Ask rules prompt twice for something superpowers already confirms | Avoided | git and gh run without prompts (allow rules + sandbox auto-allow). Only `gh release`, `gh repo delete` and `rm -rf /`, `~` ask. `main` stays protected on GitHub (PR required). | |
| 7 | Deny rules break a skill | Safe | No installed skill uses `--no-verify`, force push or `LEFTHOOK=0` (searched all installed skill files). | |
| 8 | lefthook in superpowers worktrees, and an extra `.gitignore` commit | Fixed | Git hooks live in the shared `.git` dir, so worktrees run the same hooks (tested). superpowers checks `git check-ignore -q .worktrees` before the folder exists. A `.worktrees/` pattern does not match a missing folder, so superpowers would add a line and commit. The initializer writes `.worktrees` (no slash), which matches (tested). | C4 |
| 9 | CI e2e job fails before Playwright is set up | Avoided | The job skips until `playwright.config.*` exists. | |
| 10 | Contract tests run with no staging | Avoided | The job skips until the `STAGING_URL` repo variable is set, and never runs on PRs. | |
| 11 | release-please PRs do not trigger CI | Known limit | GitHub does not trigger workflows from `GITHUB_TOKEN` events. Approve and merge the release PR by hand, or later switch the action to a GitHub App token. | |
| 12 | Token build output drifts from source | Guarded | The `tokens` CI job rebuilds and fails on any diff. | |
| 13 | Deny rules seen as a full security boundary | Guarded | Bash rules match command text only. The sandbox (bubblewrap) is now on, strict (`allowUnsandboxedCommands: false`) and required (`failIfUnavailable: true`), so other forms of a command are still confined. | C12 |
| 14 | `LEFTHOOK=0 git commit ...` slips past the deny rule | Fixed | Claude Code strips a leading `VAR=value` before matching rules. `agent-guard` sees the full text and blocks `LEFTHOOK*=`, `GIT_*=`, `FNOX_*=` anywhere. CI `secrets` job stays as backstop. | C13 |
| 15 | Two interviews: the gate starts grilling (more than 3 files) and icm-architect starts its own Build interview | Avoided | `MAIN.md` section 2.8: the icm-architect interview counts as the gate interview. | E6 |
| 16 | ICM makes `CLAUDE.md` a `@AGENTS.md` pointer; `agent-token-audit` fails any `@import` over 2,000 chars and counts it in the PROJECT budget | Avoided | `MAIN.md` section 2.8: with `.agent-stack.json`, `CLAUDE.md` stays the entry; the workspace keeps its own `AGENTS.md` plus one routing row. Standalone workspaces follow ICM as written. | C11 |
| 17 | icm-architect Restructure moves kit files that rules forbid editing | Avoided | `MAIN.md` section 2.8 lists the files it never moves. ICM itself archives, never deletes, and waits for approval of the migration map. | |
| 18 | `viz.html` loads cytoscape and marked from jsDelivr with no SRI | Known limit | Only on request; not for private material. Scripts themselves are standard-library Python with no network. | |
| 19 | icm-architect has no upstream tags, so Renovate cannot track it | Known limit | Pinned by commit SHA (`ICM_REF`); `fetch_src_sha` checks the fetched HEAD. Bump by hand. | |
| 20 | uv global Python pin (for graphify hooks) clashes with the user's own uv projects | Guarded | Pinned only when uv's default Python is outside `>=3.11.5,<3.15` and `~/.config/uv/.python-version` does not exist. A project `.python-version` still wins over the global pin; a project whose `requires-python` needs 3.15+ must add its own `.python-version`. | `tests/distro.sh` runs the hook with plain `uvx` |
| 21 | Commands outside the sandbox read any file (`git diff --no-index`, `gh api -F x=@file`, a symlink in the repo) | Guarded | Only git network commands, `gh`, `agent-secrets`, `agent-lessons` are excluded. `agent-guard` blocks their outside paths, `$`/`~`, `--no-index`, `--upload-pack`, `@file`/`--body-file` that resolve (symlinks too) outside the repo, and token, key, secret and extension commands of `gh`. | C14 |
| 22 | Agent rewrites the files that steer unsandboxed commands (`.git/hooks`, `.git/config`, `.claude/settings*.json`, `.mcp.json`, `~/.local/bin`) | Guarded | Edit deny rules (user settings) and project sandbox `denyWrite` (Linux needs exact paths, so `agent-project-init` writes them and creates an empty `settings.local.json`). `git config` and `git -c` are denied and blocked by the hook. | C14 |
| 23 | `agent-secrets run` runs outside the sandbox | Guarded | It runs only a command the owner allowlisted for every named secret, injects only `--only` secrets, never loads a `fnox.toml` from the repo (explicit `-c`), and redacts piped output. A glob pattern lets the agent pick arguments: prefer exact commands. | C15 |
| 24 | `cd x && git push` stays sandboxed, so SSH push fails | Known limit | Claude Code keeps any call with `cd`, a redirect or `$(...)` in the sandbox. Run git network commands alone, from the repo root. | |
| 25 | Caches written by sandboxed commands are used later outside it (`~/.npm/_npx` for MCP servers, `~/.cache/ms-playwright`) | Known limit | `allowWrite` opens `~/.npm`, `~/.cache`, `~/.local/share/rtk` so installs and tests work. A poisoned cache could reach an MCP server at its next start. Follow-up: separate MCP npm cache. | |
| 26 | Playwright MCP (outside the sandbox) cannot reach a dev server started inside it | Known limit | On Linux the sandbox has its own network namespace. Start the dev server yourself, or let Playwright's `webServer` start it inside `npx playwright test`. | |
| 27 | Docker inside the sandbox | Known limit | The Docker socket is not reachable. Owner adds `"excludedCommands": ["docker build *"]` to the repo `.claude/settings.json` when the `container` component needs it. | |
| 28 | Auto-update runs bootstrap while a Claude session uses the plugins and settings it changes | Avoided | `agent-stack-update` skips while any `claude` process of the user runs, and tries again the next night. `--verify` warns after 8 days with no good run. | `update.sh` `claude_busy`, `tests/update-test.sh` |
| 29 | Auto-update and `agent-lessons stack-sync` both use the kit clone | Avoided | stack-sync runs from a session, so the update skips then; stack-sync returns to the previous branch; `install.sh` switches to `main` and refuses local changes; the update refuses local commits on `main`. A refused run is logged and retried. | `update.sh`, `lessons.sh` |
| 30 | An agent edits the timer or runner so the nightly run (outside the sandbox) runs its code | Guarded | Deny `Edit(~/.local/bin/**)`, `Edit(~/.config/agent-stack/**)`, `Edit(~/.config/systemd/**)`; sandboxed Bash cannot write there. | `PERM_DENY` |
