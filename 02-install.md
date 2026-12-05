# 02. What gets installed, and why

## Server: `bootstrap.sh` step order

`install.sh` runs first (POSIX sh, so `curl | sh` works before bash exists): with `--install-prereqs` it installs the missing base packages for the distro (`/etc/os-release` `ID`, `ID_LIKE` to apt, dnf, yum, zypper, pacman or apk; root, else `sudo`, else `doas`), clones `~/agent-stack` (new server) or fast-forwards it (update, refuses local changes), then runs `bootstrap.sh` with the same flags. `bootstrap.sh` sources the same package helpers from `install.sh` (`AGENT_STACK_LIB=1`).

| # | Step | Writes to |
|---|---|---|
| 0 | `--install-prereqs` only: missing base packages (distro package manager), gh `2.103.3` and Node `22.23.5` tarballs (sha256 pinned; musl: distro `nodejs`), uv, Claude Code | system packages, `~/.local/bin/`, `~/.local/share/agent-stack/` |
| 1 | Check prereqs (warns if git identity is missing) | nothing |
| 2 | RTK `v1.3.0`, OSS edition | `~/.local/bin/rtk` |
| 3 | graphify CLI `0.9.126` on Python `>=3.11.5,<3.15`; pins uv's global default to that range only if the default is outside it and you have no pin | `uv tool`, `~/.local/bin/graphify`, maybe `~/.config/uv/.python-version` |
| 4 | gitleaks, osv-scanner, opengrep, lefthook: release binaries, sha256 pinned per CPU (opengrep: `manylinux` or `musllinux` by libc) | `~/.local/bin/` |
| 5 | zizmor `1.33.1` | `uv tool` |
| 6 | Plugins: superpowers, ponytail, graphify, i-have-adhd, diagram-design, ToB differential-review, insecure-defaults, supply-chain-risk-auditor | `~/.claude/plugins`, `settings.json` |
| 7 | Copied skills: grilling, domain-modeling, grill-with-docs, retro, writing-for-agents, deployment-patterns, canary-watch, icm-architect (pinned by commit SHA; skip with `WITH_ICM=0`) | `~/.claude/skills/` |
| 8 | Core rules (all agents) + main-session rules | `~/.claude/CLAUDE.md`, `~/.claude/agent-stack/MAIN.md` |
| 9 | `rtk init -g --auto-patch` | 1 hook in `settings.json`, `~/.claude/RTK.md` |
| 10 | Token env, MAIN.md SessionStart hook, permission guards (ordered merge, keeps your rules) | `settings.json` `env`, `hooks.SessionStart`, `permissions` |
| 11 | Ponytail level; ADHD compact (flag removed) or full (`ADHD_MODE=full`) | `~/.config/ponytail/config.json`, `~/.claude/.i-have-adhd-always` |
| 12 | Template, `agent-project-init`, `agent-token-audit` (shebang set to a Python 3.8+: distro, else uv), `agent-lessons`, `/lesson` skill, stack lessons inbox, kit path | `~/.claude/templates/`, `~/.local/bin/`, `~/.claude/skills/lesson/`, `~/.claude/agent-stack/` |
| 13 | GitHub access: `gh` login (device code with a terminal, or `GH_TOKEN`); kit deploy key via `agent-lessons push-key` (added on GitHub when `gh` is repo admin, else printed); GitHub host keys from the `meta` API. Skip the key with `--no-push-key`. | `gh` config, `~/.ssh/agent-stack-kit`, `~/.ssh/known_hosts`, kit clone push URL |
| 14 | Verify, including `agent-token-audit`, Claude login, and the kit repo: up to date, dry-run push over SSH, last `mirror-sync` run | nothing |

Backups: `~/.claude/backup-agent-stack-<timestamp>/`.

## Permission guards added

| Type | Rules | Replaces |
|---|---|---|
| deny | `Bash(*--no-verify*)`, `Bash(*LEFTHOOK=0*)`, force push forms, `Read`/`Edit` of `.env*` (not `.env.example`), `Read(**/*.pem)`, `Read(**/*.key)` | ECC `block-no-verify`, `config-protection`, GateGuard destructive bash |
| ask | `git reset --hard`, `git clean -f`, `rm -rf /...`, `rm -rf ~...`, push to `main`/`master`, `gh release`, `gh repo delete` | ECC destructive bash checks |

These stop the commands Claude usually writes. They are not a sandbox (see `06-components.md` C13).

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
| 9 | Trail of Bits: 3 of 47 plugins. | `static-analysis` and `semgrep-rule-creator` need Semgrep (opengrep owns SAST). `gh-cli` hooks WebFetch. ToB has no tags, so it installs `main`. |
| 10 | opengrep `1.33.1`, not `2.x`. | `v2.0.0` and `v2.1.0` tags have no release binaries yet. Rules: `p/default` (Semgrep Rules License, internal use) + your `.opengrep/rules/`. |
| 11 | No Trivy. | osv-scanner also scans images. Trivy actions had tags hijacked in March 2026. |
| 12 | Local hooks: gitleaks + commit message only. | Fast, never blocks on old findings. Heavy scans in CI. |
| 13 | Components gated by detection + `.agent-stack.json`. | Only what the repo needs: fewer tools, fewer tokens. |
| 14 | Playwright MCP with `--isolated`. | Parallel subagents cannot share one browser profile. |
| 15 | Renovate app with `minimumReleaseAge: 3 days` and action digest pinning. | Hijacked releases are usually pulled within hours. |
| 16 | Rules split: short core for every agent, main rules by SessionStart hook. | `CLAUDE.md` is loaded by every subagent; the main rules are not needed there. |
| 17 | Token env: `PONYTAIL_MAP=0`, `PONYTAIL_SUBAGENT_MATCHER`, `GRAPHIFY_HOOK_NUDGE_CAP=1`. ADHD compact. | Measured savings in `05-self-improvement-and-tokens.md`. |
| 18 | Lessons: automatic capture + `/lesson`; promote in `/retro`; project inbox committed; stack lessons sent to this kit repo by `agent-lessons stack-sync` (file-based, works on Forgejo, no host CLI). | One loop for gotchas and small decisions. The command never pushes: you push. |
| 19 | icm-architect: copied skill, pinned by commit SHA, default on. Only when asked. Its interview is the gate interview; in kit repos `CLAUDE.md` stays the entry. | Upstream has no tags. One interview per task. A `@AGENTS.md` import over 2,000 chars fails `agent-token-audit`. |

## Hook map after install

| Event | Hooks | Can block? |
|---|---|---|
| SessionStart | superpowers, ponytail, agent-stack MAIN.md, i-have-adhd (full mode only), graphify (compact only) | no |
| SubagentStart | ponytail (not for Explore, Plan) | no |
| UserPromptSubmit | ponytail mode tracker | no |
| PreToolUse Bash | RTK rewrite (respects deny/ask), graphify reminder | deny rules apply first |
| PreToolUse Read/Glob/Grep | graphify reminder | no |
| git pre-commit / commit-msg | gitleaks / Conventional Commits | yes, by design (rule 5 escape) |

## Do not

- Do not run `graphify install` (the plugin already ships it).
- Do not install `ecc@ecc`, the mattpocock plugin, or ToB `static-analysis`, `gh-cli`, `semgrep-rule-creator`.
- Do not add osv-scanner or opengrep to local git hooks.
