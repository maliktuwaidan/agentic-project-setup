# Overview: what agent-stack is and how it works

For first-time readers: whole picture, with links to details.

## In plain words

AI coding agent: program that reads codebase, runs commands, changes files when asked. Out of box it has no fixed way of working: can skip tests, print a password, start too many jobs, forget yesterday's lesson.

agent-stack: setup kit for Linux server where such an agent works. One command installs agent, fixed set of tools, written rules, and small programs that check agent while it works. Second command prepares one code repo. Kit is shell and Python scripts plus Markdown; not a service, nothing to log in to.

| Who | What they get |
|---|---|
| Server owner | Same tested setup everywhere, one update command, checks that say what is wrong |
| Developer | Agent that plans first, writes tests, keeps files small, opens PR, answers in one fixed shape |
| Kit maintainer | One repo for versions, rules and lessons from all servers |

Installer sets up Claude Code today. Rules fit any AI tool ([AGENTS.md](AGENTS.md)).

**Owner and maintainer:** GitHub account [maliktuwaidan](https://github.com/maliktuwaidan), hosts this repo, approves each merge. Contact: open an [issue](https://github.com/maliktuwaidan/agentic-project-setup/issues). Issues are public: no private data.

**Know this first:** by default agent runs every shell command with no prompt and no sandbox, so it can read every key on server. Owner's choice (decisions 31 and 68 in [02-install.md](02-install.md)). Use server and accounts where that is acceptable, and protect main branch of your repos.

## Words used here

| Word | Meaning |
|---|---|
| Agent | AI program. Main session: the one you talk to. Subagent: helper it starts for one task |
| Session, transcript | One conversation, and its file on server |
| Hook | Small program run at fixed moment, e.g. before each command. Can add hint or refuse call |
| Skill, plugin | Skill: instructions for one kind of work. Plugin: package of skills and hooks |
| MCP server | Helper process that gives agent extra tools, e.g. browser |
| Forge | Site hosting git repos and pull requests: GitHub, GitLab, Forgejo and others |
| Pin | Exact version kit installs, with checksum where one exists |
| Lesson | Short note on mistake or surprise, later a rule or check |
| Decision N | Numbered choice with reason, in [02-install.md](02-install.md) |
| musl, glibc | Two versions of C library Linux programs need. Alpine: musl; other supported systems: glibc. Some tools have no musl build |
| fnox, age | Secrets store tool, and encryption it uses per value |
| ToB | Trail of Bits, security company. Kit installs 3 of its review plugins |
| ECC | Large third-party plugin for AI coding agents. Kit copies only 2 deploy skills |

## The parts

| Part | Where in this repo | What it does |
|---|---|---|
| Installer | `install.sh`, `bootstrap.sh`, `lib/bootstrap-*.sh` | Clones or updates kit, installs tools, plugins, skills, rules, hooks, settings, then checks |
| Rules | `03*.md`, `output-styles/`, `tools/` | What agent must do, as numbered steps |
| Skills and agents | `skills/`, `agents/` | Instructions for lessons and token cost; small helper agent |
| Guards and helpers | `.py` and `.sh` files in root | Installed as `agent-*` commands; many run as hooks |
| Repo setup | `project-init.sh`, `lib/init-*.sh`, `project-template/` | Adds docs, git hooks, CI to one repo, only parts it needs |
| Tests | `tests/`, `.github/workflows/distro-install.yml` | Behavior tests, and real install on each supported distro |

README lists [every file](README.md#files), [every third-party tool](README.md#the-stack).

## What is installed where

Everything goes into one user's home folder. Only distro packages need root.

| Place on server | Content |
|---|---|
| `~/agent-stack` | Clone of this repo. Updates run from it |
| `~/.local/bin` | Tools and `agent-*` commands |
| `~/.local/share/agent-stack` | Node, copies of kit scripts, source caches |
| `~/.claude` | Settings, hooks, plugins, skills, rules of Claude Code. Your own lines and settings stay |
| `~/.agents/agent-stack` | Link to rule files, for other AI tools |
| `~/.config/agent-stack`, `~/.config/fnox` | Saved answers, secrets store |
| `~/.local/state/agent-stack`, `~/.local/state/agent-context-nudge` | Logs, reports, counters |
| Each prepared repo | `.agent-stack.json` (which parts are on), docs, `lefthook.yml`, CI files ([full list](project-template/PROJECT-SETUP.md)) |

Install steps in order: [02-install.md](02-install.md#server-bootstrapsh-step-order).

## What runs when

| Moment | What runs | Can it stop agent? |
|---|---|---|
| Session starts | Rules are loaded | no |
| You send message | Reminder when conversation is long; busy note when server is full | Only very long conversation, once |
| Before command, edit or new agent | Guards: secret files, full CPU or memory, bad waits, too long conversations, subagent's number of calls | yes |
| After tool call | Big pictures shrunk; reminder in long conversation | no |
| Git commit in prepared repo | File size and commit message checks | yes |
| Git push in web repo | Browser tests, when web files changed | yes |
| Every hour, only when you turned it on | `agent-stack-update`: at most one update a day, only while agent is idle | no |
| Every Monday between 04:30 and 05:30 server time (with cron: between 04:00 and 05:00), only when you turned it on (`--token-report`) | `agent-token-usage --weekly`: local report of where tokens went; adds cost notes, numbers only, to lesson inbox | no |
| While Claude Code runs, at its start and from time to time | Updates itself in background, new version from next start (off: `DISABLE_AUTOUPDATER` set to `1` in `env` of its settings). Deletes its old session files ([how old](#data-and-secrets)) | no |
| Server starts, only when you shared an MCP server | The [shared MCP bridge](02-install.md#shared-mcp-bridge-service-and-port) | no |
| Every 3 days, in prepared GitHub repo | Security scan in CI, and `ci` workflow ([when each job runs](project-template/PROJECT-SETUP.md#when-the-workflows-run)) | Scan blocks a deploy that calls `scripts/security-gate.sh` |
| In kit's own repo, not on your server | Test installs per distro ([when](04-verify.md#d-distro-install-tests-kit-changes)); mirror sync after each push to `main` | Red `gate` blocks merge |

All hooks, limits, off switches: [hook map](02-install.md#hook-map-after-install).

## How one task flows

1. You ask. Agent reads code, states what change touches.
2. Small work: short plan. Big or risky work: questions first, then written decisions.
3. After your approval agent writes tests and code, often with several subagents.
4. It opens pull request. Repo's checks run.
5. It merges on green checks, or leaves that to you: your choice per repo (`.merge.policy`).
6. Lessons are collected. On `/retro` they become rules or checks; finished sessions and merged branches are removed.

Hands-off build and ship after one approval exists, off by default (decision 71).

## What it talks to over the network

| Connection | When | Credential |
|---|---|---|
| Download sites and package registries ([list](01-prereqs.md)) | install and update | none |
| Kit repo on GitHub, read | install, update, checks (these also read state of its mirror job when `gh` is logged in) | none; your `gh` login for mirror job |
| Kit repo on GitHub, deploy key | install adds this server's key, with write access, when your `gh` login is repo admin. Off: `--no-push-key` | your `gh` login |
| Kit repo on GitHub, push over SSH | when you push lesson branches; with key present, each install, update and check also tests it with dry run that sends nothing | deploy key of this server |
| GitHub issues of kit repo | failed install or update, when `gh` is logged in. No logs; names and token-like values removed, but issue is public. Off: `--no-report` | your `gh` login |
| Forge of each repo | push, pull requests, merges | deploy key, token or `gh` login, per repo |
| AI provider | always while agent works: your prompts and files it reads go there. Agent tool, not kit | your account or API key |
| Shared MCP bridge | only when turned on. Listens on `127.0.0.1` only ([service and port](02-install.md#shared-mcp-bridge-service-and-port)) | [local token](02-install.md#shared-mcp-bridge-service-and-port) |
| MCP servers in prepared repo's `.mcp.json`: Playwright (web repos) and context7 (only with `--with context7`) | `npx` gets pinned npm package when server starts. Playwright then opens pages agent asks for; context7 looks up library docs online | kit sets none |
| Security data: osv.dev and deps.dev (known holes in dependencies), semgrep.dev (scan rules) | security scan in prepared GitHub repo's CI, and on server when agent runs `osv-scanner` or `opengrep`. Package names and versions go to osv.dev | none |
| Renovate, a GitHub app you install on prepared repo | on its own schedule: reads repo, opens pull requests for updates | app's access to that repo, given on GitHub |
| Forgejo mirror of kit repo (CI of kit repo, not your server) | push to `main`: `mirror-sync.yml` asks mirror to sync | repo secret `FORGEJO_TOKEN` ([setup](02-install.md#secrets-agent-secrets)) |

Kit opens no outside port, needs no inbound connection.

| When this is down | What happens |
|---|---|
| Download site, or checksum is wrong | Install stops and names step: run again later. Two optional parts only warn: Pillow (pictures not shrunk) and upgrade of shared MCP bridge |
| GitHub, for kit repo | Installed setup keeps working. `install.sh` stops; auto-update skips, tries again an hour later; failure reports wait on server |
| Forge of repo | Work and commits on server go on. Push, pull requests, merges fail: redo when it is back |
| AI provider | Agent cannot answer. Kit has no second provider |
| npm or service behind MCP server | That server's tools do not work. No replacement |
| Security data sites | Scan job fails. Deploy that calls `scripts/security-gate.sh` is blocked until scan passes: run `security.yml` again |
| Renovate | No update pull requests. Nothing else stops |
| Forgejo mirror | `mirror-sync` job retries up to 3 times, then fails. Mirror still syncs on its own schedule |

## Data and secrets

| Data | Where | Personal data? | Kept how long |
|---|---|---|---|
| Secrets | Encrypted store in `~/.config/fnox` and `~/.config/agent-stack/secrets` | can be | until you remove them |
| Key of store | `~/.config/fnox/agent-stack-ed25519` | no | **Kit makes no backup:** [copy key and store offline](02-install.md#back-up-and-restore-the-store) |
| Token of shared MCP bridge | Plain text, not in store: `~/.config/agent-stack/mcp-share/token` and `env` in `~/.claude/settings.json`, both mode 600 | no | until you [rotate it](02-install.md#shared-mcp-bridge-service-and-port) |
| Logins of `gh` and agent tool | Not in store: `gh` in `~/.config/gh` or system keyring, agent tool in `~/.claude/.credentials.json` | your account names | until you log out ([renew them](02-install.md#rotate-a-secret-or-the-store-key)) |
| Command history of RTK, tool that shortens command output | `~/.local/share/rtk`: `history.db` holds agent's shell commands, `recall.db` full output of shortened ones. Exposure scan does not look there | yes: all that command or its output shows | RTK defaults: commands 90 days; outputs 30 days, at most 200. `rtk config` shows yours |
| Transcripts | `~/.claude/projects`, written by agent tool. Audits read them on server | yes: all you type, files agent reads | `/retro` deletes finished, audited sessions. Agent tool deletes the rest 30 days after last use (its setting `cleanupPeriodDays`; kit does not set it), but keeps its desktop app's sessions at any age (limit: `desktopSessionCleanupPeriodDays`) |
| Memory: notes agent tool keeps for itself about you and your repos | `~/.claude/projects/<repo>/memory/`, beside transcripts | yes: e.g. your role, preferences, corrections | until you delete it: neither 30 days nor `/retro` removes it |
| Other session files of agent tool | in `~/.claude`: `file-history` (files as they were before agent's change), `plans`, `tasks`, `uploads`, `paste-cache`, `session-env` | yes: file contents, plans, what you attach or paste | agent tool deletes after same 30 days. `/retro` deletes those of session it deletes, except `plans` and `paste-cache` |
| Prompt history | `~/.claude/history.jsonl`, written by agent tool | yes: prompts you typed in terminal session | until you delete it |
| Audit details, logs, counters | `~/.local/state/agent-stack` | can be: audit details hold short transcript pieces, audit index holds session titles and folders. Token-like values masked, names not | [per file](04-verify.md#logs-and-reports) |
| Failure reports | same folder, then public issue | your `gh` account is shown; user and host name removed | on server until sent |
| Git identity | your git config; each commit carries it | yes: name and email. Kit's own repo: `agent-lessons identity` sets public one | as long as repo |
| Your settings before change | `~/.claude/backup-agent-stack-<time>` | what your settings hold | newest 5, and any that holds skill of yours |
| Lessons | `docs/lessons/` in each repo; kit: inbox in `~/.claude/agent-stack` | must not be | kit's are committed to this public repo after review |

No database, no central server. `agent-secrets run` gives secrets to one command at a time and removes values from its output: keeps them out of repos and transcripts, does not hide them from agent that looks for them. Details: [secrets](02-install.md#secrets-agent-secrets).

## How a change reaches a server

1. Maintainer opens pull request to `main` ([rules](AGENTS.md)).
2. `gate` check must be green: lint, behavior tests, test installs.
3. Squash merge is release. No version tags: server's version = commit of its `~/agent-stack`.
4. Server takes it when owner runs `~/agent-stack/install.sh`, or within about a day with auto-update on.
5. Installer ends with server checks. Again any time: `~/agent-stack/bootstrap.sh --verify`.
6. Bad version: [roll back](UPGRADE.md#roll-back).

Server update does not change repos: run `agent-project-init` in repo again. Raise a pin: [UPGRADE.md](UPGRADE.md#bump-pins).

## Where to start

| You want to | Read or do |
|---|---|
| Set up a server | [01-prereqs.md](01-prereqs.md), then README [quick start](README.md#quick-start) |
| Choose options | [RECOMMENDATIONS.md](RECOMMENDATIONS.md) |
| Prepare a repo | `agent-project-init --dry-run` in it, then [PROJECT-SETUP.md](project-template/PROJECT-SETUP.md) |
| Update or go back | [UPGRADE.md](UPGRADE.md) |
| Fix a failed check | [04-verify.md](04-verify.md) |
| Understand a choice | Decisions in [02-install.md](02-install.md#decisions-taken), overlaps in [06-components.md](06-components.md) |
| Lower token cost | [05-self-improvement-and-tokens.md](05-self-improvement-and-tokens.md) |
| Change kit | [AGENTS.md](AGENTS.md), then tests it names. First try in container: [04-verify.md](04-verify.md#d-distro-install-tests-kit-changes) |
| Report a problem | Issue on kit repo, without private data |

`LESSONS-LOG.md` is history. Retired decisions stay in table with note.

## What does not apply

- No web page, API, database, staging or production environment: kit is files on server.
- No Windows or macOS install: Linux only ([supported systems](01-prereqs.md)).
- No uninstall command. Backup folders hold your earlier settings.
- No license file in repo.
