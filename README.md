# agent-stack v4: Claude Code server setup

One script sets up the server. One command per repo adds only the parts that repo needs.

The rules are written for any AI: each is a step with an ID, `In` (when), `Do` and `Check` (proof), and a reply names the steps it followed. The installer sets up Claude Code; another AI tool can read the same files at `~/.agents/agent-stack/` and the `AGENTS.md` of each repo.

New here? Read [OVERVIEW.md](OVERVIEW.md) first: what the kit is, its parts, what runs when, network, data, and where to start.

## Quick start

New server (normal user with `sudo` or `doas`, or root):

```bash
curl -fsSL https://raw.githubusercontent.com/maliktuwaidan/agentic-project-setup/main/install.sh \
  | sh -s -- --install-prereqs
# Alpine has no curl yet: wget -qO- <same URL> | sh -s -- --install-prereqs
claude                             # log in once, then start a NEW session
```

Tested on every PR and every push to `main` that touches the scripts or rules, and every week (`distro-install` workflow): Debian 12 and 13, Ubuntu 24.04 (x64, arm64) and 26.04, Fedora, Rocky 9 and 10, Amazon Linux 2023, openSUSE Leap 15.6 and Tumbleweed (weekly only), Arch, Alpine 3.22+ (x64; musl on arm64 is not supported: no tree-sitter wheels for graphify). Also as a normal user with `sudo` (Debian) and `doas` (Alpine). Other distros: install the base packages by hand (see `01-prereqs.md`), then run without `--install-prereqs`.

Update an installed server (best way, roll back and the opt-in daily auto-update: [UPGRADE.md](UPGRADE.md)):

```bash
~/agent-stack/install.sh                 # fast-forward the kit, re-run bootstrap (idempotent)
~/agent-stack/install.sh --auto-update   # same, and update by itself from now on (at most once a day, while Claude is idle)
```

Server still on Node 22: run `~/agent-stack/install.sh --install-prereqs` once. It moves the kit's Node to the pinned LTS. No Bash sandbox since decision 31: every Bash command runs with no prompt, and the agent can read every key and token on the server (owner choice).

`install.sh` clones or updates `~/agent-stack`, then runs `bootstrap.sh`. Bootstrap installs the stack, allows every Bash command (no sandbox), sets up the secrets store (`agent-secrets`), logs in `gh` (device code, or `GH_TOKEN`), makes the kit deploy key and adds it on GitHub when `gh` is repo admin, then verifies the server and the kit repo. Flags: `--install-prereqs`, `--no-push-key` (server never sends stack lessons), `--verify`, `--auto-update` / `--no-auto-update` (daily `agent-stack-update`, kept until changed), `--token-report` / `--no-token-report` (weekly token report, off by default, kept), `--no-report` / `--report` (failure reports, on by default, kept until changed), `--private-repos` / `--no-private-repos` and `--gh-git` / `--no-gh-git` (asked once with a terminal, kept), `--no-chromium` / `--chromium` (Chromium for web e2e and Playwright MCP is required on glibc servers: install and verify fail without it; turn it off only on a server with no web repos; kept), `--no-bypass` / `--bypass` (new sessions start in bypass mode: no permission prompts and no safety check of a call; off: auto mode; never as root; kept, decision 68). Env: `WITH_RETRO=0`, `WITH_TOB=0`, `WITH_ICM=0` skip those skills. With no terminal (cloud-init, CI) set `GH_TOKEN`; nothing waits for input.

Per repo:

```bash
cd <some-repo>
agent-project-init --dry-run       # see what it detects
agent-project-init                 # write only the missing files
agent-token-audit                  # check token budgets
agent-token-usage --project .      # where the tokens went in this repo's sessions (last 7 days)
agent-hiccups pending --project .  # sessions of this repo not audited yet (flagged first); /retro audits every repo's
agent-lessons status               # lessons and sessions waiting for /retro
agent-headless-check               # before a test that runs headless claude -p: exit 77 (skip) when not logged in
agent-mcp-share import ~/.mcp.json # optional: one shared copy of each stdio MCP server for all sessions (status: agent-mcp-share status)
```

Secrets (owner, in your own terminal; agents can only use them):

```bash
agent-secrets set DATABASE_URL                       # hidden prompt, stored age-encrypted on this server
agent-secrets allow DATABASE_URL 'npm run migrate'   # the only commands that may get it
agent-secrets set CONTEXT7_API_KEY --global          # kit tokens and MCP keys: --global
agent-secrets ssh-new SSH_DEPLOY                     # SSH key in the store; prints the .pub to add on the forge
```

The agent runs `agent-secrets run --only DATABASE_URL -- npm run migrate`. The value goes to that process only, and its output is redacted. With no sandbox the agent could still read the store key, so this keeps values out of the repo and the transcript, not out of reach. See `02-install.md` (secrets).

Clone this kit with git (not a zip copy) so `agent-lessons stack-sync` can commit stack lessons back to it.

Recommended flags, per-repo checklist and maintenance tasks: `RECOMMENDATIONS.md`.

## Private repos and other forges

```bash
~/agent-stack/install.sh --private-repos   # once per server: installs the pinned forge CLI
cd ~/projects/private-app
agent-repo-access setup                    # host, push auth (deploy key in the store), PR token, merge policy
agent-repo-access deps                     # private dependency hosts: one read token each
agent-repo-access check
```

The agent then pushes with plain `git push` and uses `agent-forge pr create`, `pr checks N`, `pr merge N` (merges only when checks are green), `pr land N` (waits for checks, then merges: the ship tail in one call). See `02-install.md` (private repos).

## Where the repo lives

| Repo | Role |
|---|---|
| `github.com/maliktuwaidan/agentic-project-setup` | Source. Push and open PRs here. |

Servers push lessons over SSH with a per-server deploy key (`agent-lessons push-key`, run by bootstrap; the key lives in the `agent-secrets` store and ssh-agent serves it). `main` is protected: changes land through a PR.

## Files

| File | What it is |
|---|---|
| `OVERVIEW.md` | The whole kit in plain words, for a first reader: parts, what runs when, network, data, how a change reaches a server |
| `01-prereqs.md` | What the server needs |
| `02-install.md` | What the script installs, and why |
| `AGENTS.md` (`CLAUDE.md` is a link to it) | Rules for changing this kit. Mandatory: every instruction works for any AI, and is a step with an ID, `In`, `Do` and `Check` |
| `03-AGENTS.md` | Core rules for every agent (CORE-n), copied into `~/.claude/CLAUDE.md` and to `CORE.md` in the kit folder |
| `03b-MAIN.md` | Main-session rules (MAIN-n), injected at session start from `~/.claude/agent-stack/MAIN.md` |
| `03c-ICM.md` | `icm-architect` rules, read on demand from `~/.claude/agent-stack/ICM.md` (moved out of `MAIN.md` 2.8 for its budget) |
| `03d-DETAIL.md` | Detail of the main-session rules, read on demand from `~/.claude/agent-stack/DETAIL.md` when a `MAIN.md` line names a DETAIL step (moved out of `MAIN.md` for its budget) |
| `03e-AUTO.md` | Auto build rules (AUTO-n), read on demand from `~/.claude/agent-stack/AUTO.md` in a repo with `.auto.build` on (decision 71) |
| `tools/<ai-tool>/` | What one AI tool calls the neutral terms in the rules, and the steps only it needs (`TOOLS.md`). Today: `claude-code`. Another AI: copy the folder and fill in its names |
| `output-styles/agent-stack.md` | Reply contract for the main session, an output style sent with every request, installed in `~/.claude/output-styles/` (decision 60) |
| `04-verify.md` | Checks, smoke tests, deadlock tests |
| `05-self-improvement-and-tokens.md` | Learning loop and token checks |
| `06-components.md` | Which part is on when, overlap owners, deadlock analysis |
| `install.sh` | Entry point (POSIX sh): base packages for the distro, clone or update the kit, then run `bootstrap.sh` |
| `tests/distro.sh` | Distro smoke test in a clean container: fresh install, update run, unattended `agent-stack-update` run, graphify hook |
| `tests/*-test.sh` | Behavior tests in a temp HOME: `agent-secrets`, settings merge, core rules, auto-update, failure reports, `agent-project-init` settings layout and forge detection, `agent-token-usage`. CI runs all of them. |
| `tests/neutral-rules-test.sh` + `neutral_rules.py` | The rule texts name no AI vendor or tool, each step has a unique ID with `In`, `Do` and `Check`, no pointer is dead; runs in the always-on CI `changes` job |
| `tests/doc-numbers.sh` | No repeated number in any Markdown table with a `\| # \|` header (decisions, checks, overlaps, deadlocks); runs in the always-on CI `changes` job |
| `.github/workflows/distro-install.yml` | 1 lint job (all scripts, kit size check, guard, settings-merge, core-rules, auto-update, failure-report and secrets tests) + 14 distro container jobs, on PRs and pushes to `main` that touch the scripts or rules, every Monday, and by hand; openSUSE Tumbleweed is a 15th, only on Mondays and by hand. A `gate` job runs on every PR (Markdown-only ones too) and is the one check to require on `main` |
| `bootstrap.sh` | Server install, idempotent, with backups, GitHub access, checks. Pins and `main` here; the rest in `lib/bootstrap-*.sh` |
| `project-init.sh` | Installed as `agent-project-init` (parts copied to `~/.local/share/agent-stack/project-init`, linked in `~/.local/bin`): per-repo, detects components. Parts: `lib/init-*.sh` |
| `token-audit.py` | Installed as `agent-token-audit`: measures each component's token cost, enforces budgets |
| `token_audit_find.py` | Installed beside `agent-token-audit`, which imports it: file readers and each enabled plugin's folder, hooks and descriptions, and the first request of the newest session |
| `token-usage.py` | Installed as `agent-token-usage`: reads local session transcripts and shows token hot spots (agents over 40 calls, long contexts, whole-file and repeat reads, one-tool calls, schema loads, repeated hand runs); opt-in weekly report (`--token-report`) |
| `hiccups.py` + `hiccup_rules.py` + `hiccup_more.py` + `hiccup_gaps.py` + `hiccup_list.py` | Installed as `agent-hiccups`: finds hiccups in session transcripts (errors, loops, waits, owner corrections), time lost and tokens per hiccup; `record` is the async hook; procedure in `skills/lesson/hiccups.md` |
| `wait-guard.py` + `wait_guard_procs.py` | Installed as `agent-wait-guard`: hook that refuses commands that match a process by text (`pkill -f`, `killall`), background calls that hide their exit code, and in the main session waits in the foreground; the second file is imported by the hook (`AGENT_WAIT_GUARD=0` off) |
| `auto.py` + `auto_proof.py` + `auto_ready.py` | Installed as `agent-auto`: steps, limits and ship window of an auto build. Ships only the reviewed commit, after the whole notice stood in the conversation, the wait for its risk passed (5 min, 15 min, 1 hour) and the owner wrote nothing in any of its sessions |
| `rtk-hook.py` | Installed as `agent-rtk-hook`: the hook in front of `rtk hook claude`; in auto mode a compound command (`&&`, `;`, a pipe, a new line) runs as written, all others get the RTK rewrite |
| `context-nudge.py` + `context_gate.py` | Installed as `agent-context-nudge`: hook that reminds you of a fresh session in a long conversation, stops one prompt in a very long one, and refuses new agents and edits in the main session over its limit (decisions 53, 59, 64) |
| `secret-guard.py` + `secret_guard_args.py`, `secret_guard_settings.py`, `secret_guard_shell.py` | Installed as `agent-secret-guard`: hook that refuses a shell command that reads a protected secret file (decision 45) |
| `call-cap.py` | Installed as `agent-call-cap`: hook that stops a subagent after 40 tool calls (decision 50) |
| `image-fit.py` | Installed as `agent-image-fit`: hook that shrinks a big picture opened with `Read`; `crop` gives one part in full detail (decision 63) |
| `headless-check.sh` | Installed as `agent-headless-check`: tells a test whether a headless run is possible here |
| `.github/workflows/mirror-sync.yml` | Asks an optional Forgejo pull mirror to sync after a push to `main`; does nothing when its variable or secret is not set |
| `cpu-gate.sh` + `lib/cpu-gate.jq` | Installed as `agent-cpu-gate`: hooks that queue new agents and commands while the server is over 60% CPU, and refuse new agents at once on low memory (look, stop and cheap read commands pass, a call another kit guard refuses does not wait, a new conversation gets a busy note, holds are logged) (`AGENT_CPU_MAX`, `AGENT_MEM_MAX`); `status`; `run -- <cmd>` for heavy runs, one at a time |
| `mcp-share.sh` | Installed as `agent-mcp-share` (opt-in): one copy of each stdio MCP server per server behind a local bridge with a token, used by every session; `add`, `import FILE`, `rm`, `status` (decision 55) |
| `clean.py` + `clean_git.py` + `clean_todo.py` | Installed as `agent-clean`: after `/retro`, deletes finished audited sessions and removes the merged branches they left (worktree, local, remote); plan only without `--yes`; procedure in `skills/lesson/cleanup.md` |
| `secrets.sh` + `lib/secrets-keys.sh` | Installed as `agent-secrets`: secrets store (fnox, age), command allowlist, `run` with redaction, SSH keys in the store served by ssh-agent, exposure `scan` |
| `update.sh` | Installed as `agent-stack-update`: opt-in automatic kit update (systemd user timer, else cron), at most once a day, waits until Claude is idle for 30 minutes, never uses sudo |
| `report.sh` | Linked as `agent-stack-report`: a failed install or update sends a short summary (no logs) as a GitHub issue on this repo when `gh` is logged in; a repeat comments on the open issue |
| `UPGRADE.md` | How to upgrade a server and its repos, roll back, auto-update; how maintainers bump pins |
| `RECOMMENDATIONS.md` | Recommended server and repo config, owner tasks after an upgrade, per-repo checklist, periodic maintenance |
| `lessons.sh` | Installed as `agent-lessons`: inbox status, sends stack lessons to this repo, deploy key (`push-key`, `check-push`) |
| `repo-access.sh` + `lib/access-*.sh` | Installed as `agent-repo-access` (owner): private repo push auth, PR token, merge policy, private dependencies, on any forge |
| `forge.sh` | Installed as `agent-forge` (agent): PR create, checks, merge on github.com (`gh`) and GitLab, Forgejo, Gitea, Bitbucket (`forge`) |
| `skills/lesson/` | `/lesson <text>`: capture a gotcha, decision or `cost` lesson by hand |
| `skills/token-cost/` | Token cost rules (plan, parallel runs, agent size, briefs, resume, ships, checks), loaded on demand. `why.md`: the measured reason per step ID. `gotchas.md`: tool and shell gotchas, handover to the owner |
| `agents/lean-worker.md` | Subagent for one bounded edit task: short tool list, brief rules built in |
| `LESSONS-INBOX.md`, `LESSONS-LOG.md` | Stack lessons from servers: to triage, and promoted |
| `project-template/` | Docs and files the initializer copies, including the 11 project docs of `docs/project/` with `scripts/check-docs.sh` (a pull request is held until they are filled in, decision 74) and `scripts/check-file-size.sh` (code and script files under 5,000 tok; the kit CI runs it on the kit too) |

## The stack

| Role | Tool | Scope |
|---|---|---|
| Prereqs | gh `2.108.0`, Node `24.23.0` LTS (tarballs, sha256; musl: distro Node), uv, Claude Code; base packages from the distro | server |
| Agent workflow | superpowers `v7.1.0` | server |
| Code style | ponytail `v5.4.0` | server |
| Shell output | RTK `v1.4.0` OSS | server |
| Code search | graphify `0.9.134` CLI on Python `>=3.11.5,<3.15`, copied `/graphify` skill, 3 reminder hooks (no plugin, no MCP server) | server |
| Diagrams | diagram-design (commit `bba73a8`, no tags upstream) | server |
| Grilling, ADRs, retro | mattpocock/skills `v1.3.2` (5 skills) | server |
| Deploy | ECC `v2.2.3` (2 skills) | server |
| ICM workspaces, repo maps | icm-architect (commit `8bc2f56`, no tags upstream), only when asked | server |
| Reply shape | i-have-adhd `v0.5.0` (compact rules in the output style `agent-stack`: simple English, no progress lines or command text, `ANSWER`/`COMPLETED`/`TODO` replies, todo and comparison tables, per-server deploy table) | server |
| Security review | Trail of Bits: differential-review, insecure-defaults, supply-chain-risk-auditor (commit `149d7b2`, no tags upstream) | server |
| Permissions | `permissions.allow: ["Bash"]` (no prompts, no sandbox), Read and Edit deny rules for secret and steering files | server |
| Secrets for agents | fnox `1.51.0` (age) via `agent-secrets` | server |
| PRs and merges on other forges | `forge` `0.11.0` (git-pkgs/forge, sha256 pinned) via `agent-forge`; `gh` on github.com | server, only with `--private-repos` |
| Secrets, commits | gitleaks `8.30.1`, lefthook `2.3.3` | gitleaks: `security.yml` every 3 days (server copy on demand); lefthook: repo hooks |
| SAST, advisories, workflow audit | opengrep `1.33.1`, osv-scanner `2.8.1`, zizmor `1.33.1` | `security.yml` every 3 days, `security-gate.sh` before deploy (server copy on demand) |
| Release, updates | release-please action `v5.0.4`, Renovate app | repo |
| Web | Playwright `1.66.0` + axe `4.14.1` + Playwright MCP `0.0.88` with `--browser chromium` (server Chromium; screenshots cropped to the changed element: `.claude/rules/browser.md`); e2e before push, CI e2e every 3 days | repo, only if `web`; Chromium on every glibc server |
| API | Schemathesis `4.36.5` | repo, only if `api` |
| Mobile | Maestro; opt-in fastlane `2.242.0`, MobSF `v4.6.9` | repo, only if `mobile` |
| Brands | Style Dictionary `5.8.1` | repo, only if `brands` |
| Library docs | context7 MCP `4.9.20` | repo, opt-in |

## Flow of one task

```text
request -> graphify recon -> gate line (files, architecture, security)
  small -> brainstorming          big -> grilling + ADRs -> short design doc
  -> writing-plans -> subagents (ponytail, TDD, Conventional Commits, file size hook)
  -> component checks only where on (Playwright, Maestro, tokens)
  -> security trigger? differential-review + local opengrep
  -> finishing branch -> PR -> CI (secrets, SAST, deps, workflows, + component jobs)
  -> release-please -> deployment-patterns -> canary-watch (Playwright MCP) -> /retro offer
any gotcha or small decision along the way -> lesson inbox -> /retro promotes it -> clean up (sessions, branches)
```

## Update

Server owners and kit maintainers: see [UPGRADE.md](UPGRADE.md) (best way to update, what is kept, auto-update, roll back, how to bump a pin).
