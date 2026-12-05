# agent-stack v4: Claude Code server setup

One script sets up the server. One command per repo adds only the parts that repo needs.

## Quick start

```bash
git clone https://github.com/maliktuwaidan/agentic-project-setup.git ~/agent-stack
cd ~/agent-stack
./bootstrap.sh --install-prereqs   # Debian/Ubuntu. Use ./bootstrap.sh if prereqs exist.
gh auth login                      # once, so the agent can open PRs
agent-lessons push-key             # once: prints a deploy key, add it on GitHub with write access
claude                             # log in once, then start a NEW session

cd <some-repo>
agent-project-init --dry-run       # see what it detects
agent-project-init                 # write only the missing files
agent-token-audit                  # check token budgets
agent-lessons status               # lessons waiting for /retro
```

Clone this kit with git (not a zip copy) so `agent-lessons stack-sync` can commit stack lessons back to it.

## Where the repo lives

| Repo | Role |
|---|---|
| `github.com/maliktuwaidan/agentic-project-setup` | Source. Push and open PRs here. |
| `git.nexus-interdata.com/nazgrel/agentic-project-setup` | Read-only pull mirror. Syncs within seconds of a push to `main` (workflow `mirror-sync.yml`), and every 10 minutes as a fallback. Pushes to it fail. |

Servers push lessons over SSH with a per-server deploy key: `agent-lessons push-key`. `main` is protected: changes land through a PR.

## Files

| File | What it is |
|---|---|
| `01-prereqs.md` | What the server needs |
| `02-install.md` | What the script installs, and why |
| `03-CLAUDE.md` | Core rules for every agent, copied to `~/.claude/CLAUDE.md` |
| `03b-MAIN.md` | Main-session rules, injected at session start from `~/.claude/agent-stack/MAIN.md` |
| `04-verify.md` | Checks, smoke tests, deadlock tests |
| `05-self-improvement-and-tokens.md` | Learning loop and token checks |
| `06-components.md` | Which part is on when, overlap owners, deadlock analysis |
| `bootstrap.sh` | Server install, idempotent, with backups |
| `project-init.sh` | Installed as `agent-project-init`: per-repo, detects components |
| `token-audit.py` | Installed as `agent-token-audit`: measures each component's token cost, enforces budgets |
| `lessons.sh` | Installed as `agent-lessons`: inbox status, sends stack lessons to this repo |
| `skills/lesson/` | `/lesson <text>`: capture a gotcha or decision by hand |
| `LESSONS-INBOX.md`, `LESSONS-LOG.md` | Stack lessons from servers: to triage, and promoted |
| `project-template/` | Docs and files the initializer copies |

## The stack

| Role | Tool | Scope |
|---|---|---|
| Agent workflow | superpowers `v7.0.2` | server |
| Code style | ponytail `v5.3.3` | server |
| Shell output | RTK `v1.3.0` OSS | server |
| Code search | graphify `0.9.126` | server |
| Diagrams | diagram-design (main) | server |
| Grilling, ADRs, retro | mattpocock/skills `v1.3.2` (5 skills) | server |
| Deploy | ECC `v2.2.3` (2 skills) | server |
| Reply shape | i-have-adhd `v0.4.1` | server |
| Security review | Trail of Bits: differential-review, insecure-defaults, supply-chain-risk-auditor (main) | server |
| Guards | Claude Code `permissions.deny` / `ask` | server |
| Secrets, commits | gitleaks `8.30.1`, lefthook `2.3.1` | server + repo hooks |
| SAST, advisories, workflow audit | opengrep `1.33.1`, osv-scanner `2.7.1`, zizmor `1.33.1` | CI (server copy on demand) |
| Release, updates | release-please action `v5.0.0`, Renovate app | repo |
| Web | Playwright `1.65.2` + axe `4.14.1` + Playwright MCP `0.0.86` | repo, only if `web` |
| API | Schemathesis `4.35.0` | repo, only if `api` |
| Mobile | Maestro; opt-in fastlane `2.242.0`, MobSF `v4.6.9` | repo, only if `mobile` |
| Brands | Style Dictionary `5.8.0` | repo, only if `brands` |
| Library docs | context7 MCP `4.9.4` | repo, opt-in |

## Flow of one task

```text
request -> graphify recon -> gate line (files, architecture, security)
  small -> brainstorming          big -> grilling + ADRs -> short design doc
  -> writing-plans -> subagents (ponytail, TDD, Conventional Commits, gitleaks hook)
  -> component checks only where on (Playwright, Maestro, tokens)
  -> security trigger? differential-review + local opengrep
  -> finishing branch -> PR -> CI (secrets, SAST, deps, workflows, + component jobs)
  -> release-please -> deployment-patterns -> canary-watch (Playwright MCP) -> /retro offer
any gotcha or small decision along the way -> lesson inbox -> /retro promotes it
```

## Update

Change a pin at the top of `bootstrap.sh` or `project-init.sh`, then run `./bootstrap.sh` again. For a plugin, remove its marketplace first (`claude plugin marketplace remove <name>`). Repos keep their files: Renovate updates the pins inside them.
