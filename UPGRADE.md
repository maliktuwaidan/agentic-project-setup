# Upgrade agent-stack

Two parts: server owners (update a server and its repos) and kit maintainers (bump pins, release).

## Part 1: server owners

### Best way, step by step

| Step | Do | Why |
|---|---|---|
| 1 | `cd ~/agent-stack && git fetch -q && git log --oneline HEAD..origin/main` | See what changes before it runs. |
| 2 | Close your Claude sessions on this server. | Bootstrap changes plugins, hooks, settings; a running session keeps old ones. |
| 3 | `~/agent-stack/install.sh`, in your own terminal (not inside Claude session) | Fast-forwards kit, runs bootstrap, checks. Safe to run again. Session started before decision 31 keeps its old sandbox: `~/.local/bin` is read-only there, install fails. With terminal it also asks new questions once (private repos, gh-git). |
| 4 | Read checks at end. Each `WARN` line says what to do. | E.g. "rerun with --install-prereqs" or "add the deploy key". |
| 5 | Only when check asks: `~/agent-stack/install.sh --install-prereqs` | Needs root, `sudo` or `doas`. Moves Node and gh to pins, adds missing base packages and Chromium's libraries, on every supported distro (apt, dnf, zypper, pacman, apk). Since decision 42 a missing Chromium library fails install: run once on each glibc server, or `--no-chromium` on server with no web repos. |
| 6 | Start NEW Claude session. | Hooks, skills, rules load only at session start. |
| 7 | Per repo, on new branch: `agent-project-init --dry-run`, then `agent-project-init` (once after decision 31: add `--drop-old-sandbox`). Do steps it prints, `lefthook install`, commit, open PR. | Adds new kit files. Older repos get lines to change by hand in `lefthook.yml` and `ci.yml` (decisions 39 and 40: drop gitleaks hook and `ci.yml` security jobs, add web pre-push, CI `e2e` on schedule), deploy gate step, required checks to remove. `--drop-old-sandbox` removes old kit `sandbox` block from `.claude/settings.json`, only when kit wrote every value in it. |
| 8 | Several servers: update one, use it a day, then the rest. | Canary: problem hits one server, not all. |

Claude Code updates itself. Check warns it is older than 2.1.285: run `claude update`.

Decision 65: repo with `CLAUDE.md` and no `AGENTS.md` gets one more step: `git mv CLAUDE.md AGENTS.md && ln -s AGENTS.md CLAUDE.md && git add CLAUDE.md`. Use link, not file with `@AGENTS.md`: Claude Code does not load that import when started in subfolder. Windows clone needs `core.symlinks` on. Until then repo works as before; only other AI tools do not find its rules.

After update: owner tasks in `RECOMMENDATIONS.md` (section 2).

Decision 74: `agent-forge` merges no pull request in prepared repo until its 11 docs in `docs/project/` are filled in. Per repo: branch, `agent-project-init`, ask agent `fill in the project docs from the code`, one pull request (passes its own gate). Then make `Project docs` a required check.

`agent-project-init` does not overwrite an existing `.github/workflows/security.yml`: in older repo replace every `/tmp` in it with `$RUNNER_TEMP` by hand, also bare one in `tar ... -C /tmp`.

### What an update keeps

| Your item | What update does |
|---|---|
| Your lines in `~/.claude/CLAUDE.md` | Kept. Kit owns only its block (`<!-- agent-stack core` to `<!-- agent-stack: end -->`). |
| Your `env` values and rules in `~/.claude/settings.json` | Kept, merges only add. Read and Edit deny rules are added again every run. Once, with decision 31: kit's old Bash deny, ask and allow rules, `agent-guard` hook and sandbox values are removed, `"Bash"` is allowed; a rule you add back later stays. bubblewrap, socat, bwrap AppArmor profile stay installed; remove if you want. |
| Kit deploy key `~/.ssh/agent-stack-kit` | Moved into `agent-secrets` store (`SSH_AGENT_STACK_KIT`), plain file deleted. Same key: no change on GitHub. Push uses `agent-secrets ssh`. |
| Repo secret names | Moved once from `owner__repo` to `host__owner__repo` (store file, allowed commands, `.pub` folder), first time a command runs in that repo. |
| New questions (decision 33) | Asked once on manual update with terminal: private repos here? let git use gh login? Answer kept. Auto-update never asks (off until answered). |
| Ponytail level, ADHD mode | Kept. ADHD mode changes only when you pass `ADHD_MODE=full` or `compact`. |
| Output style (`outputStyle`) | Yours kept. None set: kit sets `agent-stack` (reply contract, decision 60); `Default` counts as choice. `output-styles/agent-stack.md` is kit's file, replaced. |
| Plugin data and `pluginConfigs` | Kept when plugin pin changes (re-pin with `--keep-data`). |
| Repo files | Never overwritten. Files you deleted are not made again. Component turned off with `--without` stays off. |
| Auto-update on or off | Kept. Changes only with `--auto-update` or `--no-auto-update`. |
| Weekly token report on or off | Kept. Changes only with `--token-report` or `--no-token-report` (or `agent-token-usage --enable` / `--disable`). |
| Hiccup audit state (`~/.local/state/agent-stack/hiccups/`) | Kept: audited marks, false alarms, details. 3 hiccup hooks are added; `WITH_HICCUP_HOOKS=0 ~/agent-stack/install.sh` removes them (your own hooks stay). Trigger rules or their cost changed: first scan analyses every session again once (under a minute); audited ones stay audited. |
| CPU gate and queue (decisions 49, 54) | Changed on update: 60% of total CPU holds new agents and commands; low memory (over 70% and under 1536 MB available, `AGENT_MEM_FREE_MIN`) refuses new agents and workflows at once and holds heavy runs, nothing else. Over CPU limit: wait in queue; held 10 minutes: agent sends call again (decision 51: never dropped; first message of conversation is let in with busy note). Before update check server normally uses less (`free -m`). Change in `~/.claude/settings.json` `env`: `"AGENT_CPU_MAX": "80"`, `"AGENT_MEM_MAX": "85"`, `"AGENT_CPU_WAIT": "300"` (seconds); `"100"` turns a limit off. Your values are kept. New sessions only. |
| Shared MCP servers (decision 55) | Kept: list, token and port in `~/.config/agent-stack/mcp-share/`, service, `AGENT_MCP_SHARE_TOKEN` in `settings.json` `env`. Update moves bridge to kit's pin and restarts it; sessions reconnect. Nothing added where you shared no MCP server. |
| `/retro` scope (decision 47) | Not set by kit: audits every session you still see in Claude Code, in every repo, not archived ones. `"AGENT_RETRO_SESSIONS"` and `"AGENT_RETRO_DAYS"` in `~/.claude/settings.json` `env` are yours, kept. First scan after update reads every transcript once. |
| Agent `lean-worker`, skill `token-cost` | Kit files, replaced on each update. Your own `lean-worker.md` is moved to backup folder once. |
| Failure reports on or off | Kept. Changes only with `--report` or `--no-report`. |
| Permission mode (`permissions.defaultMode`) | Changed on update (decision 68): new sessions start in `bypassPermissions`: no permission prompts, no safety check of call; one-time warning is accepted for you. Old kit default `auto` moves to it once; other modes stay, also `auto` you set after update. Keep `auto`: `~/agent-stack/install.sh --no-bypass` (kept; run before server's auto-update takes this change). Root always gets `auto`. |
| Auto-compact window (`autoCompactWindow`) | Yours kept. None set: kit sets `800000` (decision 53). Old kit default `400000` moves to it once; to keep 400000, set it again after update. |
| Context reminder and block (decisions 53, 76) | Changed on update: reminder over 300k, block over 700k (200k and 600k before). Your `AGENT_CONTEXT_NUDGE` and `AGENT_CONTEXT_BLOCK` are kept. Adds one `PostToolUse` hook on every tool (reminder on owner's answer, and inside long turn once per 50k past limit); your own `PostToolUse` hooks are kept. |
| Wait guard | Changed on update: `agent-wait-guard` now also refuses, in main session and subagents, commands that match a process by text: `pgrep -f` in loop that sleeps, `pkill -f`, `killall`, and a `kill` beside `pgrep -f` unless its PID is known to be another thing (a number, `%1`, `$!`, `$$`, a PID file). `pkill` limited by `-P` (not `-P 1`), `-g`, `-s` or `-F` passes. Instead: note PID at start (`cmd & pid=$!`), then `kill "$pid"`. Hidden exit codes of background calls are refused in subagents too, also with a `date` after pipeline. `"AGENT_WAIT_GUARD": "0"` in `settings.json` `env` turns whole guard off. |
| RTK hook | Changed on update: plain `rtk hook claude` entry in `settings.json` becomes kit's `agent-rtk-hook`, once, env prefix kept. In auto mode it leaves compound commands as written. |
| Context gate (decisions 59, 64, 76) | Changed on update: one `PreToolUse` hook on `Agent`, `Workflow`, `Bash`, `Edit`, `Write`, `ExitPlanMode` and session-start tool. Main session over 350k (250k before): refuses new agents, workflows, `agent-forge pr land`, and `Edit` and `Write` except on hand-off notes (state, plan, checklist, brief and like), memory, lesson and temp files (full list: decision 64). Over 300k (100k before): refuses plan approval once per session when no question offered a fresh session. Before session start: lists repo's worktrees. `AGENT_CONTEXT_GATE` and `AGENT_CONTEXT_PLAN` in `settings.json` `env` change limits (0 = off). |

Before changing a file, bootstrap copies it to `~/.claude/backup-agent-stack-<time>/`. Keeps newest 5 backup folders, and any that holds skill of yours.

### Automatic update (opt-in)

Turn on: `~/agent-stack/install.sh --auto-update` (or `agent-stack-update --enable`).
Turn off: `~/agent-stack/install.sh --no-auto-update` (or `agent-stack-update --disable`).
Status: `agent-stack-update --status`. Checks (`bootstrap.sh --verify`) show it too.

How it works:

| Item | Detail |
|---|---|
| When | Timer tries every hour (systemd user timer, else cron, minute set by host name). At most one run a day (server time): after update, good or failed, or check that found nothing new, next one is next day. Older nightly timer becomes hourly with next update (decision 58). |
| Waits for Claude | Runs only when no Claude session of this user was active for 30 minutes: no file under `~/.claude/projects` (transcripts of sessions and subagents) changed. Open but idle session does not stop it. Activity unreadable, or no such folder: counts as active. Skipped run (also when kit cannot be fetched) is tried again an hour later. Session that waits over 30 minutes for one command writes nothing, counts as idle. |
| Steps | Lock; stop when today's run is done; skip while Claude session is active; fetch kit; stop when nothing is new; else run `install.sh` with no terminal. |
| Never | Uses `sudo`. Node, gh and base package bumps stay manual: checks say when (step 5 above). |
| Never | Runs local commits: when your `main` in `~/agent-stack` has commits not on GitHub, it stops and logs it. |
| Never | Touches your repos. Run `agent-project-init` in repo yourself (step 7 above). |
| Deploy key | Remembers `--no-push-key` when you turn it on with that flag. |
| Log | `~/.local/state/agent-stack/update.log` (over 2,000 lines: cut to last 1,000). Last result: `~/.local/state/agent-stack/last-update`. Why last run was skipped: `agent-stack-update --status`, line `last skip` (gone after next run that is not skipped). |
| Alerts | Checks warn when last run failed, or no run worked for 8 days (a session always active). Then, with no session active, `agent-stack-update --run --force`: ignores activity check and once-a-day limit. |
| Logged out | Systemd user timer runs only while you are logged in, unless lingering is on. `--enable` tries `loginctl enable-linger`; fails: ask root to run it once. |

Trade-off: whatever is merged to `main` reaches servers within a day, at first hourly try with 30 idle minutes, also in daytime. `main` needs PR and green CI, so risk is low. Want to read every change first: keep auto-update off there, use canary step 8.

### Failure reports

Install or update fails: server keeps short summary, sends it as GitHub issue on kit repo when `gh` is logged in. Same failure again (same step, distro, kit commit): comment on open issue.

| Item | Detail |
|---|---|
| Sent | Step, exit code, message, file and line, distro, CPU, kit commit, tool versions. No logs. Home path, user and host name, token-like values are removed. |
| Repo is public | Anyone can read issue. The `gh` account that sends it is shown. |
| Turn off | `~/agent-stack/install.sh --no-report` (kept until `--report`), or `AGENT_STACK_REPORT=0` for one run |
| Check | `agent-stack-report status`, `agent-stack-report show` (what would be sent) |
| No gh login | Summary waits in `~/.local/state/agent-stack/reports/`; next run sends it, or `agent-stack-report send` |

### Roll back

One server:

1. Turn off auto-update: `agent-stack-update --disable`. Left on, next run installs bad `main` again. Stays off until you turn it on.
2. Find last good commit: `git -C ~/agent-stack log --oneline -10`.
3. Run that version: `cd ~/agent-stack && git switch -q --detach <sha> && bash bootstrap.sh`.
4. `main` good again: `~/agent-stack/install.sh` (switches back to `main`), then `~/agent-stack/install.sh --auto-update` if server had it on.
5. Single settings file: copy it back from newest `~/.claude/backup-agent-stack-*` folder.

Every server (maintainer):

1. Undo bad commit with new one: `git revert <sha>` on branch, PR, green `gate`, squash merge. Never rewrite `main`: servers only fast-forward.
2. Servers with auto-update take revert by next day. Sooner: `agent-stack-update --run --force` on server, no session active.
3. Other servers: `~/agent-stack/install.sh`. Server rolled back by hand: step 4 above.

Repo: revert commit that `agent-project-init` made.

## Part 2: kit maintainers

### Bump pins

1. Check upstream. Tags: `git ls-remote --tags --refs https://github.com/<owner>/<repo>`. Node: `https://nodejs.org/dist/index.json`. npm: `npm view <pkg> version time`. PyPI: `https://pypi.org/pypi/<pkg>/json`. Gems: `https://rubygems.org/api/v1/versions/<gem>/latest.json`. Untagged repos (diagram-design, Trail of Bits, icm-architect): compare `git ls-remote <url> HEAD` with pinned SHA.
2. Take version only when at least 3 days old (same rule as Renovate `minimumReleaseAge`). Newer: write date it can go in, in pin comment. Bridge of `agent-mcp-share` is pinned in `mcp-share.sh` (`PROXY_V`); after bump run `tests/mcp-share-test.sh` with that version on PATH.
3. Check release has files: binaries for every CPU and libc, checksum file (fnox has none: hash assets, check with `gh attestation verify`), Python wheels for every distro in CI.
4. Read changes of plugins and skills (hooks run on every session): new hooks, network calls, changed flag files.
5. Edit pin and sha256 at top of `bootstrap.sh` or `project-init.sh`. Update version in `README.md` (stack table), `01-prereqs.md` and `02-install.md`.
6. Test: `bash -n` and `shellcheck -S warning` on scripts (CI pins shellcheck 0.12.0 by sha256; use same version), `zizmor` on workflows, `tests/*-test.sh`, one fresh and one upgrade container run (`04-verify.md` part D: `tests/distro.sh` does both).
7. Open PR. Wait for `distro-install` `gate` job (covers lint and install jobs that run on PR; openSUSE Tumbleweed runs only on Mondays and by hand: start `distro-install` by hand for change to package or install steps; Markdown-only PRs outside rule files skip the rest). Squash-merge.
8. Servers with auto-update take it by next day, once Claude is idle 30 minutes. Tell other owners to run `~/agent-stack/install.sh`. Node, gh or base package bump needs `--install-prereqs` on every server: say so in PR.

Repos keep their own pins (Playwright, axe, Style Dictionary and so on): Renovate updates those.

### Pin rules

| Kind | How it is pinned | Who updates it |
|---|---|---|
| Binaries (gh, Node, gitleaks, osv-scanner, opengrep, lefthook, fnox, forge) | Version + sha256 per CPU (and libc for opengrep, fnox) | You, by PR |
| RTK | Tag + sha256 of its install script (`RTK_REF`, `RTK_INSTALL_SHA`) | You, by PR |
| Python tools (graphify CLI, zizmor, Pillow, mcp-proxy) | Version (`GRAPHIFY_PY`, `ZIZMOR_PY`, `PILLOW_PY`; `PROXY_V` in `mcp-share.sh`) | You, by PR |
| Plugins with tags (superpowers, ponytail, i-have-adhd) | Tag | You; bootstrap re-pins marketplace on servers |
| Plugins and skills without tags (diagram-design, Trail of Bits, icm-architect) | Full 40-char commit SHA | You, by hand |
| Copied skills (mattpocock, ECC, graphify: `GRAPHIFY_REF`, same version as `GRAPHIFY_PY`) | Tag | You |
| Repo tools (`project-init.sh`) | Version | You for new repos; Renovate inside repos |
| GitHub Actions | Commit SHA | Renovate |
