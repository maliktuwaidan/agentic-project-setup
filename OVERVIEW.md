# Overview: what agent-stack is and how it works

For a reader who has never seen the kit. It gives the whole picture and links to the document that holds each detail.

## In plain words

An AI coding agent is a program that reads a codebase, runs commands and changes files when a person asks for it. Out of the box it has no fixed way of working: it can skip tests, print a password, start too many jobs or forget what it learned yesterday.

agent-stack is a setup kit for a Linux server where such an agent works. One command installs the agent, a fixed set of tools around it, written rules, and small programs that check the agent while it works. A second command prepares one code repository. The kit is shell and Python scripts plus Markdown; it is not a service, and there is nothing to log in to.

| Who | What they get |
|---|---|
| Server owner | The same tested setup on every server, one command to update it, a list of checks that says what is wrong |
| Developer | An agent that plans first, writes tests, keeps files small, opens a pull request and answers in one fixed shape |
| Kit maintainer | One repo where versions, rules and lessons from all servers come together |

The installer sets up Claude Code today. The rules are written for any AI tool ([AGENTS.md](AGENTS.md)).

**Owner and maintainer:** the GitHub account [maliktuwaidan](https://github.com/maliktuwaidan), which hosts this repo and approves each merge. Contact: open an [issue](https://github.com/maliktuwaidan/agentic-project-setup/issues). Issues are public: no private data in them.

**Know this first:** by default the agent runs every shell command with no prompt and no sandbox, so it can read every key on the server. This is the owner's choice (decisions 31 and 68 in [02-install.md](02-install.md)). Use a server and accounts where that is acceptable, and protect the main branch of your repos.

## Words used here

| Word | Meaning |
|---|---|
| Agent | The AI program. The main session is the one you talk to; a subagent is a helper it starts for one task |
| Session, transcript | One conversation, and the file on the server that records it |
| Hook | A small program the agent tool runs at a fixed moment, for example before each command. It can add a hint or refuse the call |
| Skill, plugin | Instructions the agent loads for one kind of work; a plugin is a package of skills and hooks |
| MCP server | A helper process that gives the agent extra tools, for example a browser |
| Forge | A site that hosts git repos and pull requests: GitHub, GitLab, Forgejo and others |
| Pin | The exact version the kit installs, with a checksum where there is one |
| Lesson | A short note about a mistake or surprise, later turned into a rule or a check |
| Decision N | A numbered choice with its reason, in [02-install.md](02-install.md) |
| musl, glibc | Two versions of the C library that Linux programs need. Alpine uses musl, the other supported systems use glibc; some tools have no musl build |
| fnox, age | The tool that keeps the secrets store, and the encryption it uses for each value |
| ToB | Trail of Bits, a security company. The kit installs 3 of its review plugins |
| ECC | A large third-party plugin for AI coding agents. The kit copies only 2 deploy skills from it |

## The parts

| Part | Where in this repo | What it does |
|---|---|---|
| Installer | `install.sh`, `bootstrap.sh`, `lib/bootstrap-*.sh` | Clones or updates the kit, installs tools, plugins, skills, rules, hooks and settings, then checks the result |
| Rules | `03*.md`, `output-styles/`, `tools/` | What the agent must do, as numbered steps |
| Skills and agents | `skills/`, `agents/` | Extra instructions for lessons and token cost; a small helper agent |
| Guards and helpers | the `.py` and `.sh` files in the root | Installed as `agent-*` commands; many of them run as hooks |
| Repo setup | `project-init.sh`, `lib/init-*.sh`, `project-template/` | Adds docs, git hooks and CI to one repository, only the parts it needs |
| Tests | `tests/`, `.github/workflows/distro-install.yml` | Behavior tests, and a real install on each supported Linux distribution |

The README lists [every file](README.md#files) and [every third-party tool](README.md#the-stack).

## What is installed where

Everything goes into the home folder of one user. Only the packages of the Linux distribution need root.

| Place on the server | Content |
|---|---|
| `~/agent-stack` | The clone of this repo. Updates run from it |
| `~/.local/bin` | Tools and the `agent-*` commands |
| `~/.local/share/agent-stack` | Node, copies of the kit scripts, source caches |
| `~/.claude` | Settings, hooks, plugins, skills and rules of Claude Code. Your own lines and settings are kept |
| `~/.agents/agent-stack` | Link to the rule files, for other AI tools |
| `~/.config/agent-stack`, `~/.config/fnox` | Your saved answers, and the secrets store |
| `~/.local/state/agent-stack`, `~/.local/state/agent-context-nudge` | Logs, reports and counters |
| Each prepared repo | `.agent-stack.json` (which parts are on), docs, `lefthook.yml`, CI files ([full list](project-template/PROJECT-SETUP.md)) |

Install steps in order: [02-install.md](02-install.md#server-bootstrapsh-step-order).

## What runs when

| Moment | What runs | Can it stop the agent? |
|---|---|---|
| A session starts | The rules are loaded | no |
| You send a message | A reminder when the conversation is long; a busy note when the server is full | Only a very long conversation, once |
| Before a command, edit or new agent | Guards for secret files, for full CPU or memory, for bad waits, for too long conversations, and for a subagent's number of calls | yes |
| After a tool call | Big pictures are made smaller; a reminder in a long conversation | no |
| A git commit in a prepared repo | File size and commit message checks | yes |
| A git push in a web repo | Browser tests, when web files changed | yes |
| Every hour, only when you turned it on | `agent-stack-update`: at most one update a day, only while the agent is idle | no |
| Every Monday between 04:30 and 05:30 server time (with cron: between 04:00 and 05:00), only when you turned it on (`--token-report`) | `agent-token-usage --weekly`: a local report of where tokens went. It also adds cost notes, numbers only, to the lesson inbox | no |
| While Claude Code runs, at its start and from time to time | It updates itself in the background; the new version is used from the next start (off: `DISABLE_AUTOUPDATER` set to `1` in `env` of its settings). It also deletes its old session files ([how old](#data-and-secrets)) | no |
| The server starts, only when you shared an MCP server | The [shared MCP bridge](02-install.md#shared-mcp-bridge-service-and-port) | no |
| Every 3 days, in a prepared GitHub repo | Security scan in CI, and the `ci` workflow ([when each job runs](project-template/PROJECT-SETUP.md#when-the-workflows-run)) | The scan blocks a deploy that calls `scripts/security-gate.sh` |
| In the kit's own repo, not on your server | Test installs on each distro ([when](04-verify.md#d-distro-install-tests-kit-changes)); a mirror sync after each push to `main` | A red `gate` blocks the merge |

All hooks, their limits and how to switch each one off: [hook map](02-install.md#hook-map-after-install).

## How one task flows

1. You ask. The agent looks at the code and states what the change touches.
2. Small work gets a short plan. Big or risky work gets questions first, and written decisions.
3. After your approval the agent writes tests and code, often with several subagents.
4. It opens a pull request. The checks of the repo run.
5. It merges when the checks are green, or leaves that to you: your choice per repo (`.merge.policy`).
6. Lessons are collected. When you type `/retro` they become rules or checks, and finished sessions and merged branches are removed.

Hands-off building and shipping after one approval exists, and is off by default (decision 71).

## What it talks to over the network

| Connection | When | Credential |
|---|---|---|
| Download sites and package registries ([list](01-prereqs.md)) | install and update | none |
| The kit repo on GitHub, read | install, update, checks. The checks also read the state of its mirror job when `gh` is logged in | none; your `gh` login for the mirror job |
| The kit repo on GitHub, deploy key | install adds this server's key, with write access, when your `gh` login is admin of the repo. Off: `--no-push-key` | your `gh` login |
| The kit repo on GitHub, push over SSH | when you push lesson branches; on a server that has the key, each install, update and check also tests it with a dry run that sends nothing | the deploy key of this server |
| GitHub issues of the kit repo | a failed install or update, when `gh` is logged in. The summary has no logs; names and token-like values are removed, but the issue is public. Off: `--no-report` | your `gh` login |
| The forge of each repo | push, pull requests, merges | deploy key, token or `gh` login, per repo |
| The AI provider | always while the agent works: your prompts and the files it reads go there. This is the agent tool, not the kit | your account or API key |
| Shared MCP bridge | only when you turned it on. It listens on `127.0.0.1` only ([service and port](02-install.md#shared-mcp-bridge-service-and-port)) | [a local token](02-install.md#shared-mcp-bridge-service-and-port) |
| MCP servers in a prepared repo's `.mcp.json`: Playwright (web repos) and context7 (only with `--with context7`) | `npx` gets the pinned package from npm when the agent tool starts the server. Playwright then opens the pages the agent asks for; context7 looks up library docs online | the kit sets none |
| Security data: osv.dev and deps.dev (known holes in dependencies), semgrep.dev (scan rules) | the security scan in a prepared GitHub repo's CI, and on the server when the agent runs `osv-scanner` or `opengrep`. Package names and versions go to osv.dev | none |
| Renovate, a GitHub app you install on a prepared repo | on its own schedule it reads the repo and opens pull requests for updates | the app's access to that repo, given on GitHub |
| Forgejo mirror of the kit repo (CI of the kit repo, not your server) | a push to `main`: `mirror-sync.yml` asks the mirror to sync | repo secret `FORGEJO_TOKEN` ([setup](02-install.md#secrets-agent-secrets)) |

The kit opens no port to the outside and needs no inbound connection.

| When this is down | What happens |
|---|---|
| A download site, or a checksum is wrong | The install stops and names the step: run it again later. Two optional parts only warn: Pillow (pictures are then not made smaller) and the upgrade of the shared MCP bridge |
| GitHub, for the kit repo | The installed setup keeps working. `install.sh` stops; auto-update skips and tries again an hour later; failure reports wait on the server |
| The forge of a repo | Work and commits on the server go on. Push, pull requests and merges fail: do them again when it is back |
| The AI provider | The agent cannot answer. The kit sets up no second provider |
| npm or the service behind an MCP server | That server's tools do not work. The kit sets up no replacement |
| The security data sites | The scan job fails. A deploy that calls `scripts/security-gate.sh` is blocked until a scan passes: run `security.yml` again |
| Renovate | No update pull requests. Nothing else stops |
| The Forgejo mirror | The `mirror-sync` job tries again up to 3 times, then fails. The mirror still syncs on its own schedule |

## Data and secrets

| Data | Where | Personal data? | Kept how long |
|---|---|---|---|
| Secrets | Encrypted store in `~/.config/fnox` and `~/.config/agent-stack/secrets` | can be | until you remove them |
| Key of the store | `~/.config/fnox/agent-stack-ed25519` | no | **The kit makes no backup:** [copy key and store offline](02-install.md#back-up-and-restore-the-store) |
| Token of the shared MCP bridge | Plain text, not in the store: `~/.config/agent-stack/mcp-share/token` and `env` in `~/.claude/settings.json`, both mode 600 | no | until you [rotate it](02-install.md#shared-mcp-bridge-service-and-port) |
| Logins of `gh` and the agent tool | Not in the store: `gh` in `~/.config/gh` or the system keyring, the agent tool in `~/.claude/.credentials.json` | your account names | until you log out ([renew them](02-install.md#rotate-a-secret-or-the-store-key)) |
| Command history of RTK, the tool that shortens command output | `~/.local/share/rtk`: `history.db` holds the agent's shell commands, `recall.db` the full output of shortened ones. The exposure scan does not look there | yes: all that a command or its output shows | RTK's defaults: commands 90 days; outputs 30 days, at most 200. `rtk config` shows yours |
| Transcripts | `~/.claude/projects`, written by the agent tool. The audits read them on the server | yes: all you type, and the files the agent reads | `/retro` deletes finished, audited sessions. The agent tool deletes the rest 30 days after the last use (its setting `cleanupPeriodDays`; the kit does not set it), but keeps sessions of its desktop app at any age (limit: `desktopSessionCleanupPeriodDays`) |
| Memory: notes the agent tool keeps for itself about you and your repos | `~/.claude/projects/<repo>/memory/`, beside the transcripts | yes: for example your role, preferences and corrections | until you delete it: neither the 30 days nor `/retro` removes it |
| Other session files of the agent tool | in `~/.claude`: `file-history` (copies of files from before the agent changed them), `plans`, `tasks`, `uploads`, `paste-cache`, `session-env` | yes: file contents, plans, what you attach or paste | the agent tool deletes them after the same 30 days. `/retro` deletes those of a session it deletes, except `plans` and `paste-cache` |
| Prompt history | `~/.claude/history.jsonl`, written by the agent tool | yes: the prompts you typed in a terminal session | until you delete it |
| Audit details, logs, counters | `~/.local/state/agent-stack` | can be: audit details hold short pieces of transcripts, and the audit index holds session titles and folders. Token-like values are masked, names are not | [per file](04-verify.md#logs-and-reports) |
| Failure reports | the same folder, then a public issue | your `gh` account is shown; user and host name are removed | on the server until sent |
| Git identity | your git config; each commit carries it | yes: name and email. For the kit's own repo `agent-lessons identity` sets a public one | as long as the repo |
| Your settings before a change | `~/.claude/backup-agent-stack-<time>` | what your settings hold | the newest 5, and any that holds a skill of yours |
| Lessons | `docs/lessons/` in each repo; for the kit an inbox in `~/.claude/agent-stack` | must not be | the kit's are committed to this public repo after review |

There is no database and no central server. Secrets are given to one command at a time with `agent-secrets run`, and the values are removed from its output. That keeps them out of repos and transcripts; it does not hide them from an agent that looks for them. Details: [secrets](02-install.md#secrets-agent-secrets).

## How a change reaches a server

1. A maintainer opens a pull request to `main` ([rules](AGENTS.md)).
2. The `gate` check must be green. It covers lint, the behavior tests and the test installs.
3. The squash merge is the release. There are no version tags: a server's version is the commit of its `~/agent-stack`.
4. A server takes it when its owner runs `~/agent-stack/install.sh`, or by itself within about a day with auto-update on.
5. The installer ends with the server checks. `~/agent-stack/bootstrap.sh --verify` runs them again at any time.
6. A bad version is undone with the [roll back steps](UPGRADE.md#roll-back).

Repos do not change with a server update: run `agent-project-init` in the repo again. How to raise a pin: [UPGRADE.md](UPGRADE.md#bump-pins).

## Where to start

| You want to | Read or do |
|---|---|
| Set up a server | [01-prereqs.md](01-prereqs.md), then the README [quick start](README.md#quick-start) |
| Choose the options | [RECOMMENDATIONS.md](RECOMMENDATIONS.md) |
| Prepare a repo | `agent-project-init --dry-run` in it, then [PROJECT-SETUP.md](project-template/PROJECT-SETUP.md) |
| Update or go back | [UPGRADE.md](UPGRADE.md) |
| Fix a failed check | [04-verify.md](04-verify.md) |
| Understand a choice | Decisions in [02-install.md](02-install.md#decisions-taken), overlaps in [06-components.md](06-components.md) |
| Lower the token cost | [05-self-improvement-and-tokens.md](05-self-improvement-and-tokens.md) |
| Change the kit | [AGENTS.md](AGENTS.md), then run the tests it names. Try it in a container first: [04-verify.md](04-verify.md#d-distro-install-tests-kit-changes) |
| Report a problem | An issue on the kit repo, without private data |

`LESSONS-LOG.md` is history. Retired decisions stay in the table with a note.

## What does not apply

- No web page, API, database, staging or production environment: the kit is files on a server.
- No Windows or macOS install: Linux only ([supported systems](01-prereqs.md)).
- No uninstall command. The backup folders hold your earlier settings.
- No license file is in the repo.
