# agent-stack v4: Claude Code server setup

One script sets up server. One command per repo adds only parts that repo needs.

Rules work for any AI: each is a step with ID, `In` (when), `Do`, `Check` (proof); replies name steps followed. Installer sets up Claude Code; other AI tools read same files at `~/.agents/agent-stack/` and each repo's `AGENTS.md`.

New here? Start with [OVERVIEW.md](OVERVIEW.md): what kit is, parts, what runs when, network, data.

## Quick start

New server (normal user with `sudo` or `doas`, or root):

```bash
curl -fsSL https://raw.githubusercontent.com/maliktuwaidan/agentic-project-setup/main/install.sh \
  | sh -s -- --install-prereqs
# Alpine has no curl yet: wget -qO- <same URL> | sh -s -- --install-prereqs
claude                             # log in once, then start a NEW session
```

Tested weekly, and on every PR and push to `main` that touches scripts or rules (`distro-install` workflow): Debian 12 and 13, Ubuntu 24.04 (x64, arm64) and 26.04, Fedora, Rocky 9 and 10, Amazon Linux 2023, openSUSE Leap 15.6 and Tumbleweed (weekly only), Arch, Alpine 3.22+ (x64; musl on arm64 not supported: no tree-sitter wheels for graphify). Also as normal user with `sudo` (Debian) and `doas` (Alpine). Other distros: install base packages by hand (`01-prereqs.md`), run without `--install-prereqs`.

Update a server (steps, roll back, opt-in daily auto-update: [UPGRADE.md](UPGRADE.md)):

```bash
~/agent-stack/install.sh                 # fast-forward the kit, re-run bootstrap (idempotent)
~/agent-stack/install.sh --auto-update   # same, and update by itself from now on (at most once a day, while Claude is idle)
```

Server still on Node 22: run `~/agent-stack/install.sh --install-prereqs` once, moves kit's Node to pinned LTS. No Bash sandbox since decision 31: every Bash command runs with no prompt, agent can read every key and token on server (owner choice).

`install.sh` clones or updates `~/agent-stack`, then runs `bootstrap.sh`: installs stack, allows every Bash command (no sandbox), sets up secrets store (`agent-secrets`), logs in `gh` (device code, or `GH_TOKEN`), makes kit deploy key (added on GitHub when `gh` is repo admin), verifies server and kit repo. No terminal (cloud-init, CI): set `GH_TOKEN`; nothing waits for input.

| Flag | Does | Kept until changed |
|---|---|---|
| `--install-prereqs` | installs missing base packages, pinned gh and Node | no |
| `--verify` | checks only | no |
| `--no-push-key` | server never sends stack lessons | only with auto-update on |
| `--auto-update` / `--no-auto-update` | daily `agent-stack-update` | yes |
| `--token-report` / `--no-token-report` | weekly token report, off by default | yes |
| `--no-report` / `--report` | failure reports, on by default | yes |
| `--private-repos` / `--no-private-repos`, `--gh-git` / `--no-gh-git` | asked once with terminal | yes |
| `--no-chromium` / `--chromium` | Chromium for web e2e and Playwright MCP: required on glibc servers, install and verify fail without it; off only on server with no web repos | yes |
| `--no-bypass` / `--bypass` | new sessions start in bypass mode: no permission prompts, no safety check of call; off: auto mode; never as root (decision 68) | yes |

Env: `WITH_RETRO=0`, `WITH_TOB=0`, `WITH_ICM=0` skip those skills.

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

Agent runs `agent-secrets run --only DATABASE_URL -- npm run migrate`: value goes to that process only, output is redacted. No sandbox, so agent could still read store key: this keeps values out of repo and transcript, not out of reach. See `02-install.md` (secrets).

Clone kit with git, not zip, so `agent-lessons stack-sync` can commit lessons back.

Recommended flags, per-repo checklist, maintenance: `RECOMMENDATIONS.md`.

## Private repos and other forges

```bash
~/agent-stack/install.sh --private-repos   # once per server: installs the pinned forge CLI
cd ~/projects/private-app
agent-repo-access setup                    # host, push auth (deploy key in the store), PR token, merge policy
agent-repo-access deps                     # private dependency hosts: one read token each
agent-repo-access check
```

Agent then uses plain `git push` and `agent-forge pr create`, `pr checks N`, `pr merge N` (only on green checks), `pr land N` (waits for checks, then merges, one call). See `02-install.md` (private repos).

## Where the repo lives

| Repo | Role |
|---|---|
| `github.com/maliktuwaidan/agentic-project-setup` | Source. Push and open PRs here. |

Servers push lessons over SSH with per-server deploy key (`agent-lessons push-key`, run by bootstrap; key in `agent-secrets` store, served by ssh-agent). `main` is protected: changes land through PR.

## Files

| File | What it is |
|---|---|
| `OVERVIEW.md` | Whole kit in plain words, for first reader |
| `01-prereqs.md` | What server needs |
| `02-install.md` | What script installs, and why |
| `AGENTS.md` (`CLAUDE.md` is link to it) | Mandatory rules for changing this kit |
| `03-AGENTS.md` | Core rules for every agent (CORE-n), copied into `~/.claude/CLAUDE.md` and `CORE.md` in kit folder |
| `03b-MAIN.md` | Main-session rules (MAIN-n), injected at session start from `~/.claude/agent-stack/MAIN.md` |
| `03c-ICM.md` | `icm-architect` rules, on demand from `~/.claude/agent-stack/ICM.md` (out of `MAIN.md` 2.8 for its budget) |
| `03d-DETAIL.md` | Main-session detail, on demand from `~/.claude/agent-stack/DETAIL.md` when `MAIN.md` names a DETAIL step (out of `MAIN.md` for its budget) |
| `03e-AUTO.md` | Auto build rules (AUTO-n), on demand from `~/.claude/agent-stack/AUTO.md` where `.auto.build` is on (decision 71) |
| `tools/<ai-tool>/` | `TOOLS.md`: one AI tool's names for neutral terms, and steps only it needs. Today: `claude-code`. Another AI: copy folder, fill in its names |
| `output-styles/agent-stack.md` | Reply contract for main session: output style sent with every request, installed in `~/.claude/output-styles/` (decision 60) |
| `04-verify.md` | Checks, smoke tests, deadlock tests |
| `05-self-improvement-and-tokens.md` | Learning loop and token checks |
| `06-components.md` | Which part is on when, overlap owners, deadlocks |
| `install.sh` | Entry point (POSIX sh): base packages, clone or update kit, run `bootstrap.sh` |
| `tests/distro.sh` | Distro smoke test in clean container: fresh install, update, unattended `agent-stack-update`, graphify hook |
| `tests/*-test.sh` | Behavior tests in temp HOME (`agent-secrets`, settings merge, core rules, auto-update, failure reports, `agent-project-init` settings and forge detection, `agent-token-usage` and more). CI runs all |
| `tests/neutral-rules-test.sh` + `neutral_rules.py` | Rule texts name no AI vendor or tool; each step has unique ID, `In`, `Do`, `Check`; no dead pointer. Runs in always-on CI `changes` job |
| `tests/doc-numbers.sh` | No repeated number in Markdown tables with a `\| # \|` header (decisions, checks, overlaps, deadlocks). Runs in always-on CI `changes` job |
| `.github/workflows/distro-install.yml` | 1 lint job (scripts, size check, all behavior tests) + 14 distro container jobs: on PRs and pushes to `main` that touch scripts or rules, every Monday, by hand; openSUSE Tumbleweed is 15th, Mondays and by hand only. `gate` job runs on every PR (Markdown-only too): the one check to require on `main` |
| `bootstrap.sh` | Server install: idempotent, backups, GitHub access, checks. Pins and `main` here, rest in `lib/bootstrap-*.sh` |
| `project-init.sh` | Installed as `agent-project-init` (parts in `~/.local/share/agent-stack/project-init`, linked in `~/.local/bin`): per repo, detects components. Parts: `lib/init-*.sh` |
| `token-audit.py` | Installed as `agent-token-audit`: measures token cost per component, enforces budgets |
| `token_audit_find.py` | Imported by `agent-token-audit`: reads files, each enabled plugin's folder, hooks, descriptions, and first request of newest session |
| `token-usage.py` | Installed as `agent-token-usage`: token hot spots from local transcripts (agents over 40 calls, long contexts, whole-file and repeat reads, one-tool calls, schema loads, repeated hand runs); opt-in weekly report (`--token-report`) |
| `hiccups.py` + `hiccup_rules.py` + `hiccup_more.py` + `hiccup_gaps.py` + `hiccup_list.py` | Installed as `agent-hiccups`: finds hiccups in transcripts (errors, loops, waits, owner corrections), time lost and tokens each; `record` is async hook; procedure: `skills/lesson/hiccups.md` |
| `wait-guard.py` + `wait_guard_procs.py` | Installed as `agent-wait-guard`: hook that refuses matching a process by text (`pkill -f`, `killall`), background calls that hide exit code, and foreground waits in main session (`AGENT_WAIT_GUARD=0` off) |
| `auto.py` + `auto_proof.py` + `auto_ready.py` | Installed as `agent-auto`: steps, limits, ship window of auto build. Ships only reviewed commit, after whole notice stood in conversation, wait for its risk passed (none, 15 min, 30 min) and owner wrote nothing in any of its sessions |
| `rtk-hook.py` | Installed as `agent-rtk-hook`, in front of `rtk hook claude`: in auto mode a compound command (`&&`, `;`, pipe, new line) runs as written, others get RTK rewrite |
| `context-nudge.py` + `context_gate.py` | Installed as `agent-context-nudge`: hook that suggests a fresh session in long conversation, stops one prompt in very long one, refuses new agents and edits in main session over limit (decisions 53, 59, 64) |
| `secret-guard.py` + `secret_guard_args.py`, `secret_guard_settings.py`, `secret_guard_shell.py` | Installed as `agent-secret-guard`: hook that refuses shell commands reading protected secret files (decision 45) |
| `call-cap.py` | Installed as `agent-call-cap`: hook that stops a subagent after 40 tool calls (decision 50) |
| `image-fit.py` | Installed as `agent-image-fit`: hook that shrinks big pictures opened with `Read`; `crop` gives one part in full detail (decision 63) |
| `headless-check.sh` | Installed as `agent-headless-check`: can a headless run work here? |
| `.github/workflows/mirror-sync.yml` | Asks optional Forgejo pull mirror to sync after push to `main`; does nothing when its variable or secret is not set |
| `cpu-gate.sh` + `lib/cpu-gate.jq` | Installed as `agent-cpu-gate`: hooks that queue new agents and commands over 60% CPU, and refuse new agents at once on low memory (`AGENT_CPU_MAX`, `AGENT_MEM_MAX`). Pass: look, stop and cheap read commands, calls another kit guard refuses; new conversation gets busy note; holds are logged. `status`; `run -- <cmd>` for heavy runs, one at a time |
| `mcp-share.sh` | Installed as `agent-mcp-share` (opt-in): one copy of each stdio MCP server behind local bridge with token, for every session; `add`, `import FILE`, `rm`, `status` (decision 55) |
| `clean.py` + `clean_git.py` + `clean_todo.py` | Installed as `agent-clean`: after `/retro`, deletes finished audited sessions and their merged branches (worktree, local, remote); plan only without `--yes`; procedure: `skills/lesson/cleanup.md` |
| `secrets.sh` + `lib/secrets-keys.sh` | Installed as `agent-secrets`: secrets store (fnox, age), command allowlist, `run` with redaction, SSH keys via ssh-agent, exposure `scan` |
| `update.sh` | Installed as `agent-stack-update`: opt-in auto-update (systemd user timer, else cron), at most once a day, after Claude is idle 30 minutes, never uses sudo |
| `report.sh` | Linked as `agent-stack-report`: failed install or update sends short summary (no logs) as GitHub issue here when `gh` is logged in; a repeat comments on open issue |
| `UPGRADE.md` | Upgrade server and repos, roll back, auto-update; bump pins |
| `RECOMMENDATIONS.md` | Recommended config, owner tasks after upgrade, per-repo checklist, maintenance |
| `lessons.sh` | Installed as `agent-lessons`: inbox status, sends stack lessons here, deploy key (`push-key`, `check-push`) |
| `repo-access.sh` + `lib/access-*.sh` | Installed as `agent-repo-access` (owner): private repo push auth, PR token, merge policy, private dependencies, on any forge |
| `forge.sh` | Installed as `agent-forge` (agent): PR create, checks, merge on github.com (`gh`) and GitLab, Forgejo, Gitea, Bitbucket (`forge`) |
| `skills/lesson/` | `/lesson <text>`: capture gotcha, decision or `cost` lesson by hand |
| `skills/token-cost/` | Token cost rules, on demand (plan, parallel runs, agent size, briefs, resume, ships, checks). `why.md`: measured reason per step ID. `gotchas.md`: tool and shell gotchas, handover to owner |
| `agents/lean-worker.md` | Subagent for one bounded edit task: short tool list, brief rules inside |
| `LESSONS-INBOX.md`, `LESSONS-LOG.md` | Stack lessons from servers: waiting, and promoted |
| `project-template/` | What initializer copies, incl. 11 project docs of `docs/project/` with `scripts/check-docs.sh` (PR held until filled in, decision 74) and `scripts/check-file-size.sh` (code and script files under 5,000 tok; kit CI runs it too) |

## The stack

| Role | Tool | Scope |
|---|---|---|
| Prereqs | gh `2.108.0`, Node `24.23.0` LTS (tarballs, sha256; musl: distro Node), uv, Claude Code; base packages from distro | server |
| Agent workflow | superpowers `v7.1.0` | server |
| Code style | ponytail `v5.4.0` | server |
| Shell output | RTK `v1.4.0` OSS | server |
| Code search | graphify `0.9.134` CLI on Python `>=3.11.5,<3.15`, copied `/graphify` skill, 3 reminder hooks (no plugin, no MCP server) | server |
| Diagrams | diagram-design (commit `bba73a8`, no tags upstream) | server |
| Grilling, ADRs, retro | mattpocock/skills `v1.3.2` (5 skills) | server |
| Deploy | ECC `v2.2.3` (2 skills) | server |
| ICM workspaces, repo maps | icm-architect (commit `8bc2f56`, no tags upstream), only when asked | server |
| Reply shape | i-have-adhd `v0.5.0` (compact rules in output style `agent-stack`: simple English, no progress lines or command text, `ANSWER`/`COMPLETED`/`TODO` replies, todo and comparison tables, per-server deploy table) | server |
| Security review | Trail of Bits: differential-review, insecure-defaults, supply-chain-risk-auditor (commit `149d7b2`, no tags upstream) | server |
| Permissions | `permissions.allow: ["Bash"]` (no prompts, no sandbox), Read and Edit deny rules for secret and steering files | server |
| Secrets for agents | fnox `1.51.0` (age) via `agent-secrets` | server |
| PRs and merges on other forges | `forge` `0.11.0` (git-pkgs/forge, sha256 pinned) via `agent-forge`; `gh` on github.com | server, only with `--private-repos` |
| Secrets, commits | gitleaks `8.30.1`, lefthook `2.3.3` | gitleaks: `security.yml` every 3 days (server copy on demand); lefthook: repo hooks |
| SAST, advisories, workflow audit | opengrep `1.33.1`, osv-scanner `2.8.1`, zizmor `1.33.1` | `security.yml` every 3 days, `security-gate.sh` before deploy (server copy on demand) |
| Release, updates | release-please action `v5.0.4`, Renovate app | repo |
| Web | Playwright `1.66.0` + axe `4.14.1` + Playwright MCP `0.0.88` with `--browser chromium` (server Chromium; screenshots cropped to changed element: `.claude/rules/browser.md`); e2e before push, CI e2e every 3 days | repo, only if `web`; Chromium on every glibc server |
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

Server owners and kit maintainers: [UPGRADE.md](UPGRADE.md).
