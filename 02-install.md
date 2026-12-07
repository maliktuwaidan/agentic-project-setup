# 02. What gets installed, and why

## Server: `bootstrap.sh` step order

`install.sh` runs first (POSIX sh, so `curl | sh` works before bash exists): with `--install-prereqs` it installs the missing base packages for the distro (`/etc/os-release` `ID`, `ID_LIKE` to apt, dnf, yum, zypper, pacman or apk; root, else `sudo`, else `doas`), clones `~/agent-stack` (new server) or fast-forwards it (update, refuses local changes), then runs `bootstrap.sh` with the same flags. `bootstrap.sh` sources the same package helpers from `install.sh` (`AGENT_STACK_LIB=1`).

| # | Step | Writes to |
|---|---|---|
| 0 | `--install-prereqs` only: missing base packages (distro package manager), gh `2.106.1` and Node `24.23.0` LTS tarballs (replaces the kit's own older Node, and a gh in `~/.local/bin` older than the pin) (sha256 pinned; musl: distro `nodejs`), uv, Claude Code | system packages, `~/.local/bin/`, `~/.local/share/agent-stack/` |
| 1 | Check prereqs: stops if a base tool or ssh-keygen is missing; warns if Claude Code is older than 2.1.285 or git identity is missing | nothing |
| 2 | RTK `v1.3.0`, OSS edition | `~/.local/bin/rtk` |
| 3 | graphify CLI `0.9.127` on Python `>=3.11.5,<3.15`; pins uv's global default to that range only if the default is outside it and you have no pin | `uv tool`, `~/.local/bin/graphify`, maybe `~/.config/uv/.python-version` |
| 4 | gitleaks, osv-scanner, opengrep, lefthook, fnox `1.51.0`: release binaries, sha256 pinned per CPU (opengrep, fnox: glibc or musl build by libc) | `~/.local/bin/` |
| 5 | zizmor `1.33.1` | `uv tool` |
| 6 | Plugins: superpowers, ponytail, graphify, i-have-adhd, diagram-design, ToB differential-review, insecure-defaults, supply-chain-risk-auditor. Each marketplace is pinned (tag or commit SHA); when a pin changes, bootstrap removes and re-adds the marketplace and reinstalls its plugins. | `~/.claude/plugins`, `settings.json` |
| 7 | Copied skills: grilling, domain-modeling, grill-with-docs, retro, writing-for-agents, deployment-patterns, canary-watch, icm-architect (pinned by commit SHA; skip with `WITH_ICM=0`) | `~/.claude/skills/` |
| 8 | Core rules (all agents) + main-session rules. The kit owns only the block from `<!-- agent-stack core` to `<!-- agent-stack: end -->` in `CLAUDE.md`; your lines before or after it are kept (an older kit copy: lines after its `@RTK.md`; a CLAUDE.md from before the kit: all of it). `MAIN.md` is kit-owned. | `~/.claude/CLAUDE.md`, `~/.claude/agent-stack/MAIN.md` |
| 9 | `rtk init -g --auto-patch` | 1 hook in `settings.json`, `~/.claude/RTK.md` |
| 10 | `agent-secrets` (copied with its `lib/secrets-*.sh` parts to `~/.local/share/agent-stack/secrets/`, linked; an old `agent-guard` is removed); `agent-secrets init` (ed25519 key, store, allowlist; never overwrites) | `~/.local/bin/`, `~/.config/fnox/` (700), `~/.config/agent-stack/secrets/` (700) |
| 10b | Token env (fills only keys you have not set), MAIN.md SessionStart hook, permissions (all Bash allowed, Read and Edit deny rules), permission mode `auto` (only when you set none). Ordered merge, keeps your rules. Once, on the update that adds the `Bash` allow (decision 31): removes the kit's old Bash deny, ask and allow rules, the `agent-guard` hook and the kit's sandbox values; a rule you add back later is kept | `settings.json` `env`, `hooks`, `permissions` |
| 11 | Ponytail level `full` only when you have none; ADHD mode changes only when you pass `ADHD_MODE=full` or `ADHD_MODE=compact` (default for a new server: compact) | `~/.config/ponytail/config.json`, `~/.claude/.i-have-adhd-always` |
| 12 | Template, `agent-project-init`, `agent-token-audit` (shebang set to a Python 3.8+: distro, else uv), `agent-lessons`, `/lesson` skill, stack lessons inbox, kit path | `~/.claude/templates/`, `~/.local/bin/`, `~/.claude/skills/lesson/`, `~/.claude/agent-stack/` |
| 12b | `agent-stack-update` (always installed). Timer only with `--auto-update` (systemd user timer, daily 03:00 to 05:00, else cron); `--no-auto-update` removes it; without either flag the timer units are refreshed if on, nothing else changes. See `UPGRADE.md` | `~/.local/bin/agent-stack-update`, `~/.config/systemd/user/agent-stack-update.*` or crontab, `~/.config/agent-stack/update-args` |
| 12c | `agent-stack-report` (link to the kit `report.sh`). Failure reports on unless `--no-report` (kept until `--report`) | `~/.local/bin/agent-stack-report`, `~/.config/agent-stack/report`, waiting reports in `~/.local/state/agent-stack/reports/` |
| 12d | Private repos and other forges (decision 33): `agent-repo-access` (parts in `~/.local/share/agent-stack/repo-access/`, linked) and `agent-forge` always. Question once with a terminal, saved: private repos here? (`--private-repos` / `--no-private-repos`) On: `forge` `0.11.0` (pinned, sha256). With `gh` logged in: let git use it on github.com? (`--gh-git` / `--no-gh-git`) On: `gh auth setup-git`. No terminal and no saved answer: off for that run. | `~/.local/bin/agent-repo-access`, `agent-forge`, `forge`, `~/.config/agent-stack/private-repos`, `gh-git` |
| 13 | GitHub access: `gh` login (device code with a terminal, or `GH_TOKEN`); kit deploy key via `agent-lessons push-key` (in the store as `SSH_AGENT_STACK_KIT`, served by ssh-agent; an old plain key is moved in; added on GitHub when `gh` is repo admin, else printed); GitHub host keys from the `meta` API. Skip the key with `--no-push-key`. | `gh` config, store, `~/.ssh/agent-stack/global/SSH_AGENT_STACK_KIT.pub`, `~/.ssh/known_hosts`, kit clone push URL and `core.sshCommand` |
| 14 | Verify, including `agent-token-audit`, Claude login, the kit repo (up to date, dry-run push over SSH), `agent-secrets scan`, and with private repos on: `forge` pin and `agent-repo-access check --all` (WARN per repo) | nothing |

Backups: `~/.claude/backup-agent-stack-<timestamp>/`. Bootstrap keeps the newest 5 and never removes one that holds a moved user skill.

## Permissions (decision 31: no sandbox, every Bash command allowed)

| Type | Rules | Why |
|---|---|---|
| allow | `Bash` (every command, no prompt) | owner choice 2026-12-07 |
| deny (secret files, steering files) | `Read`/`Edit` of `.env*` (not `.env.example`), `Read(**/*.pem)`, `Read(**/*.key)`; `Read` of `~/.ssh`, `~/.config/gh`, `~/.config/fnox`, the secrets folder, `~/.claude/.credentials.json`; `Edit` of those plus `~/.claude/settings.json`, `~/.local/bin`, git config, `.git/hooks`, `.git/config`, `.claude/settings*.json`, `.mcp.json` | stops the Read and Edit tools only. Bash can still read and write these files. |
| deny (graphify MCP) | `mcp__plugin_graphify_graphify` (all tools of the plugin's MCP server) | agents use the graphify CLI (core rule 2) |
| deny (file size, kit copies) | `Edit` of `**/.file-size-baseline` and `~/.local/share/agent-stack/**` | the baseline only shrinks (`--shrink-baseline`); installed kit parts stay as installed |
| retired (removed once on update) | Bash deny rules (`--no-verify`, `LEFTHOOK=0`, force push, `fnox`, owner `agent-secrets` commands, `git config`, `git -c`, `gh auth token`, `--show-token`), all asks (`rm -rf /`, `~`, `gh release`, `gh repo delete`, older git asks), the old allow list, the `agent-guard` hook, the sandbox | decision 31 |

What still stops a bad action: branch protection on the forge (PR, linear history, no force push), the git hooks (gitleaks, Conventional Commits; an agent can skip them with `--no-verify`, CI runs the same checks), CI, and permission mode `auto` for non-Bash tools. Nothing stops a Bash command from reading keys or tokens on the server.

## Secrets (`agent-secrets`)

| Item | Where |
|---|---|
| Store | fnox `1.51.0`, age provider. Global (kit tokens, MCP keys): `~/.config/fnox/config.toml`. Per repo: `~/.config/agent-stack/secrets/repos/<owner>__<repo>.toml`. Values are age-encrypted. |
| Key | `~/.config/fnox/agent-stack-ed25519` (ed25519 from `ssh-keygen`, used by age as identity and recipient), mode 600, always unlocked (decision 32). Back it up offline: without it the values are lost. |
| Allowlist | `~/.config/agent-stack/secrets/allow.json`: per secret, the commands that may get it (exact or glob) |
| Owner (terminal) | `agent-secrets set NAME [--global]`, `rm`, `allow NAME 'CMD'`, `revoke` |
| SSH keys | `ssh-new NAME [--global] [--replace]` (new key; `--replace` rotates and drops the old key from the agent), `ssh-import NAME FILE` (moves a plain key file in, deletes the file), `ssh-pub NAME`, `ssh-load NAME`, `ssh NAME [args]` (for `core.sshCommand`). The private key lives only in the store; one ssh-agent per user (`~/.local/state/agent-stack/ssh-agent.sock`, no time limit) serves it; on disk only `~/.ssh/agent-stack/<global or owner__repo>/NAME.pub`. |
| Kit deploy key | `SSH_AGENT_STACK_KIT` (global). `agent-lessons push-key` moves an old `~/.ssh/agent-stack-kit` into the store and sets `core.sshCommand 'agent-secrets ssh SSH_AGENT_STACK_KIT'` in the kit clone. |
| Agent | `agent-secrets run --only NAME -- CMD`, `list`, `doctor`, `ci-check`, `scan` |
| Exposure scan | `agent-secrets scan` (also in every verify, so every update and nightly run): looks for each stored value (its last longest line, 12+ chars) in `~/.claude` (not `plugins`), shell history, `~/.local/state/agent-stack` and `AGENT_SECRETS_SCAN_PATHS`. Prints names and files, never values. Warn only (exit 3): rotate what it finds. |
| MCP server with a key | `.mcp.json`: `"command": "agent-secrets", "args": ["run", "--only", "KEY", "--", "npx", "-y", "<server>@<version>"]`, plus `agent-secrets allow KEY 'npx -y <server>@<version>' --global` |
| CI | no sync. Owner sets GitHub secrets; `.agent-stack.json` `.secrets.ci` lists the names, `agent-secrets ci-check` compares. |

`run` refuses when a secret has no allowed command that matches, never loads a `fnox.toml` from the repo, and passes only the `--only` secrets. Redaction covers piped output only; a command can transform a value, so allowlist exact commands. With no sandbox (decision 31) an agent that looks for a value can find it: the store keeps values encrypted at rest and out of repos, ssh-agent keeps SSH keys usable without reading them, and `scan` warns when a value shows up.

## Private repos and other forges (`agent-repo-access`, `agent-forge`)

Owner, in the repo, in a terminal: `agent-repo-access setup`, then `agent-repo-access deps` when the repo has private dependencies. Every question has a flag (`--source`, `--forge`, `--access`, `--user`, `--fingerprint`, `--merge`, `--merge-method`, `--yes`).

| Step | What it does |
|---|---|
| Source remote | `origin`, or asks when there are several (a mirror is never pushed to) |
| Forge type | github.com, gitlab.com, codeberg.org, bitbucket.org by name; other hosts by unauthenticated API probes (Forgejo, Gitea, GitLab, GitHub Enterprise), then confirmed. Kept in `.agent-stack.json` `.forge`; self-hosted hosts also get `.forge` (forge CLI config, no tokens). |
| Push auth `ssh` (default) | Deploy key `SSH_DEPLOY` in the store (repo scope), served by ssh-agent. Host key: GitHub meta API, GitLab.com published fingerprints, else `ssh-keyscan` plus your confirmation (`--fingerprint` without a terminal). Key added on the forge with a one-time admin token (not stored), or printed with the page to add it. Remote moves to SSH when the repo is private (public: only the push URL). `core.sshCommand 'agent-secrets ssh SSH_DEPLOY'`. |
| Push auth `https` (Bitbucket Cloud default: its repo keys are read-only) | Token in the store (`FORGE_TOKEN`, or `GH_TOKEN` on github.com); repo-only credential helper `agent-secrets git-credential` (helpers from other config files reset first). User per forge: `x-access-token`, `oauth2`, `x-token-auth`; Forgejo and Gitea ask. |
| Push auth `gh` | github.com only: `gh auth setup-git` |
| PR and merge | github.com: `gh` (its login, or `GH_TOKEN` from the store). GitLab, Forgejo, Gitea, Bitbucket, GitHub Enterprise: `forge` with `FORGE_TOKEN` from the store, allowed as `forge *`. Gerrit, unknown hosts: push only, or `.agent-stack.json` `.merge.command`. |
| Merge policy | `.agent-stack.json` `.merge`: `policy` `auto` (default: `agent-forge pr merge N` merges after green checks), `ask` (owner merges), `none` (push only); `method` `squash` (default), `merge`, `rebase` |
| Agent rule | `.claude/rules/forge.md` (about 90 tok): push with plain `git push`, PRs and merges only with `agent-forge` |
| Records | Server: `~/.config/agent-stack/repos/<host>__<owner>__<repo>.json` (repo folder, remote, forge, auth, key and token names). Repo: `.agent-stack.json` `.forge`, `.merge`, `.private.deps`. |
| `deps` | Finds git hosts in `.gitmodules`, `package.json`, `requirements*.txt`, `pyproject.toml`, `Cargo.toml`, `composer.json`. Per private host: read-only token `GIT_TOKEN_<HOST>` (global) and a credential helper in the global git config, so every tool that runs git works. github.com with `gh auth setup-git` on: no extra token. npm registries and Go `GOPRIVATE`: printed steps. SSH-form dependency URLs: switch to `https://` or add a deploy key. |
| `check [--all]`, `rotate`, `remove` | Fetch, dry-run push and token checks (verify runs `--all`); new key or token; undo the git settings (store values stay) |

`agent-forge pr create|view|list|checks N|merge N`, `agent-forge ci`. `pr checks` exits 0 green, 1 failed, 8 pending; `pr merge` refuses unless green.

## Repo: `agent-project-init`

It detects `web`, `api`, `mobile`, `container`, `brands`. `fastlane`, `mobsf`, `context7` are opt-in. It writes only missing files and records the result in `.agent-stack.json`. Full list: `project-template/PROJECT-SETUP.md`.

CI pins: `actions/checkout` `v7.0.1`, `actions/setup-node` `v7.2.0`, `googleapis/release-please-action` `v5.0.0`, all by commit SHA. Tool binaries in CI are checked by sha256.

## Decisions taken

| # | Decision | Why |
|---|---|---|
| 1 | ECC: 2 deploy skills only. No plugin, hooks, rules or infra skills. | ECC plugin = 328 skills, 29 hooks; GateGuard blocks subagents. |
| 2 | mattpocock: 5 skills, copied. | The plugin duplicates superpowers. |
| 3 | Grilling triggered by `CLAUDE.md` rule. | `grill-with-docs` cannot be called by the model. |
| 4 | One interview only. | Gate picks brainstorming or grilling. |
| 5 | TDD exemptions as standing permission. | Superpowers TDD vs ponytail. |
| 6 | One reply contract. | ponytail, ADHD, superpowers footers. |
| 7 | RTK OSS. | Apache-2.0 only. |
| 8 | graphify reminder mode. | Strict mode blocks reads. |
| 9 | Trail of Bits: 3 of 47 plugins. | `static-analysis` and `semgrep-rule-creator` need Semgrep (opengrep owns SAST). `gh-cli` hooks WebFetch. ToB has no tags, so it is pinned by commit SHA (diagram-design too). |
| 10 | opengrep `1.33.1`, not `2.x`. | `v2.0.0` and `v2.1.0` tags have no release binaries yet. Rules: `p/default` (Semgrep Rules License, internal use) + your `.opengrep/rules/`. |
| 11 | No Trivy. | osv-scanner also scans images. Trivy actions had tags hijacked in March 2026. |
| 12 | Local hooks: gitleaks + commit message only. | Fast, never blocks on old findings. Heavy scans in CI. |
| 13 | Components gated by detection + `.agent-stack.json`. | Only what the repo needs: fewer tools, fewer tokens. |
| 14 | Playwright MCP with `--isolated`; images allowed, but `.claude/rules/browser.md` (web repos only) keeps screenshots to the changed element and refs to `browser_find`. Not the Playwright CLI. | Parallel subagents cannot share one browser profile. Measured 2026-12-06 (MCP 0.0.86 vs CLI 0.1.25, same task): same output per step (same core, snapshots go to files in both), CLI cost more (its 16 KB skill vs ~1.8k tok of MCP schemas), and with the Bash sandbox on (before decision 31) the CLI browser died after each command. Element screenshot 64 tok vs viewport 1,229 vs full page 2,792. |
| 15 | Renovate app with `minimumReleaseAge: 3 days` and action digest pinning. | Hijacked releases are usually pulled within hours. |
| 16 | Rules split: short core for every agent, main rules by SessionStart hook. | `CLAUDE.md` is loaded by every subagent; the main rules are not needed there. |
| 17 | Token env: `PONYTAIL_MAP=0`, `PONYTAIL_SUBAGENT_MATCHER`, `GRAPHIFY_HOOK_NUDGE_CAP=1`. ADHD compact. | Measured savings in `05-self-improvement-and-tokens.md`. |
| 18 | Lessons: automatic capture + `/lesson`; promote in `/retro`; project inbox committed; stack lessons sent to this kit repo by `agent-lessons stack-sync` (file-based, works on Forgejo, no host CLI). | One loop for gotchas and small decisions. The command never pushes: you push. |
| 19 | icm-architect: copied skill, pinned by commit SHA, default on. Only when asked. Its interview is the gate interview; in kit repos `CLAUDE.md` stays the entry. | Upstream has no tags. One interview per task. A `@AGENTS.md` import over 2,000 chars fails `agent-token-audit`. |
| 20 | Secrets: fnox behind `agent-secrets` (pluggable), age backend first, values server only, per-secret command allowlist, no CI sync. Since decision 31 the agent can read the age key with Bash, so values are not hidden from it: the store keeps them encrypted at rest and out of the repo. | One wrapper for every backend fnox supports. Values reach only the child process; redaction on piped output. |
| 21 | Retired by decision 31 (was: Bash sandbox on by default). | |
| 22 | Retired by decision 31 (was: git and gh outside the sandbox, `agent-guard` checks, Bash deny rules). | |
| 23 | Retired by decision 31 (was: no sandbox `mask` / `tlsTerminate`). | |
| 24 | graphify through the CLI only; the plugin's MCP tools are denied. | Measured 2026-12-06 on Flask (2,251 nodes): MCP ignores `.graphifyrc` (budget 2000, depth 3: 1,817 vs 1,162 tok for one query), has no `def`/`callers`/`chain` (`callers` found 54 call sites, MCP neighbors none), and loads ~1,165 tok of schemas. |
| 25 | Code and script files stay under 5,000 tok (bytes / 3.6, about 18 KB): core rule 3, `scripts/check-file-size.sh` in lefthook (staged files) and CI (all files; pull requests also fail when `.file-size-baseline` gains or raises an entry). Files over the limit when the check arrives go in the baseline: they warn, must not grow, and are split when changed. The kit follows it: `bootstrap.sh` and `project-init.sh` are split into `lib/` parts. | Smaller files cost fewer tokens to read and edit, for the main session and every subagent. Docs, data, config, lockfiles, generated and vendored files do not count. |
| 26 | Updates never delete or replace project specifics. `agent-project-init`: writes only missing files, never re-creates a file the owner deleted (`.agent-stack.json` `files`), keeps owner keys and existing `paths` in `.agent-stack.json`, remembers `--with` and `--without` (`forced`, `disabled`), merges `.mcp.json` by adding only (owner key order kept), leaves `.claude/settings.json` alone, replaces only an unchanged generated Playwright entry, skips `lefthook install` when the repo has its own git hooks or another `core.hooksPath`. Bootstrap re-pin: plugins uninstalled with `--keep-data`, `pluginConfigs` saved and restored. Your own server settings: own lines in `~/.claude/CLAUDE.md`, ponytail level, ADHD mode, your `env` values and rules you add are kept; the Read and Edit deny rules are added again on every run. | Tested 2026-12-06 with an owner-edited repo (own keys, path, deleted kit files, own hooks, husky) and a real plugin re-pin. Fresh repos get the same files as before. |
| 27 | Opt-in daily auto-update: `install.sh --auto-update` installs a systemd user timer (cron when there is no user session) that runs `agent-stack-update --run`. It skips while a Claude session runs, does nothing when the kit has no new commits, refuses local commits on `main`, never uses `sudo`, logs to `~/.local/state/agent-stack/`. The choice is kept on later runs; `--verify` warns after a failed run or 8 days without a good one. | Servers fall behind when updates are manual. Off by default: whatever is merged to `main` runs on the server the next night. Prereq bumps (Node, gh, base packages) need root, so they stay manual. |
| 28 | Failure reports: a failed `install.sh` or `bootstrap.sh` run (manual or auto-update) saves a summary: step, exit code, message, file and line, distro, CPU, kit commit, tool versions. No logs. Home path, user and host name, token-like values are removed. Every run sends waiting summaries with `gh` as a GitHub issue on the kit repo, one per fingerprint (step + distro + kit commit); a repeat comments on the open issue. No `gh` login yet: the summary waits for the next run. On by default; `--no-report` or `AGENT_STACK_REPORT=0` turns it off. CI never sends (`tests/distro.sh`). | Install errors on servers reach the kit maintainer without someone copying logs. The repo is public, so only a redacted summary leaves the server, never a log. |
| 29 | `agent-project-init` writes GitHub-only files (Actions `ci.yml`, release-please, `renovate.json`, `.github/CODEOWNERS`) only for GitHub repos. Forge detected once and kept in `.agent-stack.json` (decision 33 adds `gitlab` (`.gitlab/` folder, `.gitlab-ci.yml`, gitlab.com: `.gitlab/CODEOWNERS`, MR template), `gitea` (`.gitea/` folder: `.gitea/CODEOWNERS`, PR template), `bitbucket` (bitbucket.org), `gerrit`): `.forgejo/` folder or `codeberg.org` origin = `forgejo` (`.forgejo/CODEOWNERS` with path regex, `.forgejo/pull_request_template.md`); `github.com` or no origin = `github`; any other host = `other`. `--forge` overrides. Non-GitHub repos get the CI checks as a manual step. | Forgejo reads `.github/workflows` only when `.forgejo/workflows` is missing; bare `uses:` resolve to `data.forgejo.org`, and `runs-on` labels depend on how runners were registered, so a generated workflow may never run. release-please has no Forgejo support. The owner runs no self-hosted Renovate. |
| 30 | Owner rules for every server: do tasks with commands, not browser or UI steps, unless impossible or costlier in tokens (core rule 6, all agents); finish the asked task before recommending anything else; never ask to confirm routine steps, ask only at the design gate or before destructive, security or secrets actions (MAIN.md 6.9, 6.10). Permission mode `auto` in user settings when you set none. | Fewer stalls and round trips. Since decision 31 every Bash command is allowed by rule, so auto mode (the classifier) applies to the other tools only; deny rules still block the Read and Edit tools. A repo cannot turn it on (Claude Code ignores `auto` in project settings). |
| 31 | No Bash sandbox and every Bash command allowed (`permissions.allow: ["Bash"]`). No Bash deny or ask rules, no `agent-guard` hook. Read and Edit deny rules stay. Updates remove the kit's old sandbox values and rules once; a rule you add back is kept. `agent-project-init` writes no project sandbox block; `--drop-old-sandbox` removes an old one that holds only kit values. | Owner choice 2026-12-07: no prompts and no sandbox limits (Playwright CLI, Docker, dev servers, tools that need other hosts work). Accepted cost: the agent and any command it runs can read every key and token on the server, reach any host, and write anywhere in `$HOME`. |
| 32 | Keys: one encrypted store (`agent-secrets`, fnox age), always unlocked. SSH keys live only in the store and are served by one ssh-agent per user, so git and ssh use them without a plain key file. `agent-secrets scan` warns when a stored value shows up in Claude transcripts or shell history. No expiry for tokens. | Owner choices 2026-12-07: unattended runs keep working (always unlocked), keys are not plain files on disk or in backups, and since the agent can see a key while it is used (no sandbox), a seen key is detected and rotated by hand (warn only). |
| 33 | Private repos and other forges: `agent-repo-access` (owner) sets push auth per repo (SSH deploy key in the store by default, HTTPS token where keys are read-only), the PR token and the merge policy; `agent-forge` (agent) opens, checks and merges PRs with `gh` on github.com and the pinned `forge` CLI elsewhere; private dependencies get a read token per host through a git credential helper. Store names include the host (`host__owner__repo`; old names move once). Server questions at install, saved. | Owner choices 2026-12-07: any host, both the repo and its dependencies, set up per project on the server, agents push, merge and ship. Reuses `git-pkgs/forge` (MIT, one CLI for GitHub, GitLab, Gitea/Forgejo, Bitbucket) behind a thin wrapper, so it can be swapped. Defaults: questions off, SSH key, merge auto after green checks with squash, read-only dependency tokens. |
| 34 | One reply contract for every server (`MAIN.md` section 6): between tool calls one line `DO <action>, WHY <reason>` (max 100 chars); final reply `ANSWER`, `COMPLETED` or `FINDING` (max 100 chars per item), `TODO` (action items only); todo tables ranked and numbered, columns #, Todo, Type, Description, Severity, Mandatory; Type is `Main` (the asked task), `Follow-up` (needed because of it), `Recommendation` or `Optional`; Description names the next activity; errors: cause and fix, or say the cause is unproven and give the next check (the i-have-adhd eval saw a regression when a cause was forced); "stop adhd mode" drops 6.5 to 6.8 only, so the contract stays; a pre-send check (6.1), one short question on real ambiguity and "the task wins over a rule" (6.10), `COMPLETED`/`FINDING` exempt from the 5-item cap; the `/retro` promote ladder moved to the `/lesson` skill part 4 to keep `MAIN.md` in budget; eval in `05-self-improvement-and-tokens.md`; a known next step is done, never a stop only to ask "continue?". `Next:` footer dropped (`TODO` replaces it). | Owner choice 2026-12-07: short progress lines, one reply shape, no idle stops. |
| 35 | Lessons route by project, not by server: the fix decides the inbox. Fix in the repo: `docs/lessons/inbox.md` (committed, kept in the repo). Fix in the kit or server config: the stack inbox, with no project names or paths. `agent-lessons stack-sync` stops when an entry names the project it runs in (`--force` sends anyway). `/retro` moves a misfiled stack entry into the repo inbox after approval: write, check, then remove. | The kit repo is public, so a project detail in a stack entry would leave the server in a PR. Moved entries stay in a committed file and are found again in later sessions. |

## Hook map after install

| Event | Hooks | Can block? |
|---|---|---|
| SessionStart | superpowers, ponytail, agent-stack MAIN.md, i-have-adhd (full mode only), graphify (compact only) | no |
| SubagentStart | ponytail (not for Explore, Plan) | no |
| UserPromptSubmit | ponytail mode tracker | no |
| PreToolUse Bash | RTK rewrite, graphify reminder | no |
| PreToolUse Read/Glob/Grep | graphify reminder | no |
| git pre-commit / commit-msg | gitleaks / Conventional Commits | yes, by design (rule 5 escape) |

## Do not

- Do not run `graphify install` (the plugin already ships it).
- Do not install `ecc@ecc`, the mattpocock plugin, or ToB `static-analysis`, `gh-cli`, `semgrep-rule-creator`.
- Do not add osv-scanner or opengrep to local git hooks.
