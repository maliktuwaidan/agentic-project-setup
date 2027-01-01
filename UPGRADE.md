# Upgrade agent-stack

Two parts: server owners (update a server and its repos) and kit maintainers (bump pins, release).

## Part 1: server owners

### Best way, step by step

| Step | Do | Why |
|---|---|---|
| 1 | `cd ~/agent-stack && git fetch -q && git log --oneline HEAD..origin/main` | See what changes before it runs. |
| 2 | Close your Claude sessions on this server. | Bootstrap changes plugins, hooks and settings. A running session keeps the old ones. |
| 3 | `~/agent-stack/install.sh`, in your own terminal (not from inside a Claude session) | Fast-forwards the kit, runs bootstrap, then the checks. Safe to run again. A session started before the update keeps its old rules: before decision 31 its sandbox makes `~/.local/bin` read-only, so the install fails there. With a terminal it also asks the new questions once (private repos, gh-git). |
| 4 | Read the checks at the end. Each `WARN` line says what to do. | For example "rerun with --install-prereqs" or "add the deploy key". |
| 5 | Only when a check asks: `~/agent-stack/install.sh --install-prereqs` | Needs root, `sudo` or `doas`. Moves Node and gh to the pins, adds missing base packages and Chromium's libraries. Works on every supported distro (apt, dnf, zypper, pacman, apk), not only Debian. Since decision 42 a missing Chromium library fails the install: run this once on each glibc server, or `--no-chromium` on a server with no web repos. |
| 6 | Start a NEW Claude session. | New hooks, skills and rules load only at session start. |
| 7 | In each repo, on a new branch: `agent-project-init --dry-run`, then `agent-project-init` (add `--drop-old-sandbox` once after decision 31). Do the steps it prints, `lefthook install`, commit, open a PR. | Adds new kit files to the repo. Older repos print lines to change in `lefthook.yml` and `ci.yml` by hand (since decisions 39 and 40: drop the gitleaks hook and the `ci.yml` security jobs, add the web pre-push, CI `e2e` on schedule), plus the deploy gate step and the required checks to remove. `--drop-old-sandbox` removes the old kit `sandbox` block from `.claude/settings.json`, but only when every value in it is one the kit wrote. |
| 8 | Several servers: update one first, use it for a day, then the rest. | A canary: a problem hits one server, not all. |

Claude Code updates itself. When a check warns about Claude Code older than 2.1.285, run `claude update`.

Decision 65: `agent-project-init` prints one more step in a repo that has a `CLAUDE.md` and no `AGENTS.md`: `git mv CLAUDE.md AGENTS.md && ln -s AGENTS.md CLAUDE.md && git add CLAUDE.md`. Use the link, not a file with `@AGENTS.md`: Claude Code does not load that import when it starts in a subfolder. A Windows clone needs `core.symlinks` on. Until then the repo works as before; only other AI tools do not find its rules.

After an update: the owner task list in `RECOMMENDATIONS.md` (section 2).

Decision 74: after this update `agent-forge` merges no pull request in a prepared repo until its 11 docs in `docs/project/` are filled in. Per repo: a branch, `agent-project-init`, ask the agent `fill in the project docs from the code`, one pull request (it passes its own gate). Then make `Project docs` a required check.

`agent-project-init` does not overwrite an existing `.github/workflows/security.yml`: in a repo set up earlier, replace every `/tmp` in it with `$RUNNER_TEMP` by hand, also the bare one in `tar ... -C /tmp`.

### What an update keeps

| Your item | What the update does |
|---|---|
| Your lines in `~/.claude/CLAUDE.md` | Kept. The kit owns only its block (from `<!-- agent-stack core` to `<!-- agent-stack: end -->`). |
| Your `env` values and rules in `~/.claude/settings.json` | Kept. Merges only add. The Read and Edit deny rules are added again every run. Once, on the update that brings decision 31: the kit's old Bash deny, ask and allow rules, the `agent-guard` hook and the kit's sandbox values are removed, and `"Bash"` is allowed. A rule you add back later is kept. bubblewrap, socat and the bwrap AppArmor profile stay installed; remove them if you want. |
| Kit deploy key `~/.ssh/agent-stack-kit` | Moved into the `agent-secrets` store (`SSH_AGENT_STACK_KIT`) and the plain file deleted. Same key, so GitHub needs no change. Push uses `agent-secrets ssh`. |
| Repo secret names | Moved once from `owner__repo` to `host__owner__repo` (store file, allowed commands, `.pub` folder) the first time a command runs in that repo. |
| New questions (decision 33) | Asked once on a manual update with a terminal: private repos here? let git use the gh login? The answer is kept. Auto-update never asks (off until answered). |
| Ponytail level, ADHD mode | Kept. ADHD mode changes only when you pass `ADHD_MODE=full` or `compact`. |
| Output style (`outputStyle`) | Yours kept. The kit sets `agent-stack` (the reply contract) when you set none (decision 60); `Default` counts as a choice. The file `output-styles/agent-stack.md` is the kit's and is replaced. |
| Plugin data and `pluginConfigs` | Kept when a plugin pin changes (re-pin with `--keep-data`). |
| Repo files | Never overwritten. Files you deleted are not made again. A component you turned off with `--without` stays off. |
| Auto-update on or off | Kept. Changes only with `--auto-update` or `--no-auto-update`. |
| Weekly token report on or off | Kept. Changes only with `--token-report` or `--no-token-report` (or `agent-token-usage --enable` / `--disable`). |
| Hiccup audit state (`~/.local/state/agent-stack/hiccups/`) | Kept: audited marks, false alarms and details survive updates. The 3 hiccup hooks are added on update; `WITH_HICCUP_HOOKS=0 ~/agent-stack/install.sh` removes them (your own hooks stay). After an update that changes the trigger rules or their cost, the first scan analyses every session again once (under a minute); audited sessions stay audited. |
| CPU gate and queue (decisions 49, 54) | Changed on update: 60% of total CPU holds new agents and commands; low memory (over 70% and under 1536 MB available, `AGENT_MEM_FREE_MIN`) refuses new agents and workflows at once and holds heavy runs, nothing else; what is over the CPU limit waits in a queue, and a call still held after 10 minutes is sent again by the agent (decision 51: never dropped; the first message of a conversation is let in with a busy note). Before the update, check that the server normally uses less (`free -m`). Change it in `~/.claude/settings.json` `env`: `"AGENT_CPU_MAX": "80"`, `"AGENT_MEM_MAX": "85"`, `"AGENT_CPU_WAIT": "300"` (seconds); `"100"` turns a limit off. Your values are kept. New sessions only. |
| Shared MCP servers (decision 55) | Kept: the list, the token and the port in `~/.config/agent-stack/mcp-share/`, the service, and `AGENT_MCP_SHARE_TOKEN` in `settings.json` `env`. An update moves the bridge to the kit's pin and restarts it; sessions reconnect. Nothing is added on a server where you shared no MCP server. |
| `/retro` scope (decision 47) | Not set by the kit: every session you still see in Claude Code is audited, in every repo; archived ones are left out. `"AGENT_RETRO_SESSIONS"` and `"AGENT_RETRO_DAYS"` in `~/.claude/settings.json` `env` are yours and are kept. The first scan after the update reads every transcript once. |
| Agent `lean-worker`, skill `token-cost` | Kit files, replaced on each update. Your own agent named `lean-worker.md` is moved to the backup folder once. |
| Failure reports on or off | Kept. Changes only with `--report` or `--no-report`. |
| Permission mode (`permissions.defaultMode`) | Changed on update (decision 68): new sessions start in `bypassPermissions`, with no permission prompts and no safety check of a call; the one-time warning is accepted for you. The old kit default `auto` moves to it once; every other mode stays, and so does an `auto` you set after the update. To keep `auto`: `~/agent-stack/install.sh --no-bypass` (kept; run it before a server's auto-update takes this change). Root always gets `auto`. |
| Auto-compact window (`autoCompactWindow`) | Yours kept. The kit sets `800000` when you set none (decision 53), and moves the old kit default `400000` to it once. To keep 400000, set it again after the update. |
| Context reminder and block (decision 53) | Changed on update: reminder over 200k, block over 600k (150k and 300k before). Your `AGENT_CONTEXT_NUDGE` and `AGENT_CONTEXT_BLOCK` are kept. An update adds one `PostToolUse` hook on every tool (the reminder line on the owner's answer, and inside a long turn once per 50k past the limit); your own `PostToolUse` hooks are kept. |
| Wait guard | Changed on update: `agent-wait-guard` now also refuses, in the main session and in subagents, commands that match a process by text: `pgrep -f` in a loop that sleeps, `pkill -f`, `killall`, and a `kill` beside `pgrep -f` unless its PID is known to be another thing (a number, `%1`, `$!`, `$$`, a PID file). `pkill` limited by `-P` (not `-P 1`), `-g`, `-s` or `-F` passes. Instead: note the PID at the start (`cmd & pid=$!`), then `kill "$pid"`. Hidden exit codes of background calls are now refused in subagents too, also with a `date` after the pipeline. `"AGENT_WAIT_GUARD": "0"` in `settings.json` `env` turns the whole guard off. |
| RTK hook | Changed on update: a plain `rtk hook claude` entry in `settings.json` becomes the kit's `agent-rtk-hook`, once, with its env prefix kept. In auto mode it leaves compound commands as written. |
| Context gate (decisions 59, 64) | Changed on update: one `PreToolUse` hook on `Agent`, `Workflow`, `Bash`, `Edit`, `Write`, `ExitPlanMode` and the session-start tool. Over 250k it refuses new agents, workflows and `agent-forge pr land` in the main session, and now also `Edit` and `Write` except on hand-off notes (state, plan, checklist, brief and the like), memory, lesson and temp files (full list: decision 64); over 100k it refuses a plan approval once per session when no question offered a fresh session; before a session start it lists the repo's worktrees. `AGENT_CONTEXT_GATE` and `AGENT_CONTEXT_PLAN` in `settings.json` `env` change the limits (0 = off). |

Before it changes a file, bootstrap copies it to `~/.claude/backup-agent-stack-<time>/`. It keeps the newest 5 backup folders, and any that holds a skill of yours.

### Automatic update (opt-in)

Turn on: `~/agent-stack/install.sh --auto-update` (or `agent-stack-update --enable`).
Turn off: `~/agent-stack/install.sh --no-auto-update` (or `agent-stack-update --disable`).
Status: `agent-stack-update --status`. The checks (`bootstrap.sh --verify`) show it too.

How it works:

| Item | Detail |
|---|---|
| When | The timer tries every hour (systemd user timer; no systemd user session: cron, the minute set by the host name). At most one run a day (server time): after an update, good or failed, or a check that found nothing new, the next one is the next day. A server with the older nightly timer gets the hourly one with its next update (decision 58). |
| Waits for Claude | It runs only when no Claude session of this user was active for 30 minutes: no file under `~/.claude/projects` (transcripts of sessions and subagents) changed. An open but idle session does not stop it. Activity that cannot be read, or no such folder, counts as active. A skipped run (also when the kit cannot be fetched) is tried again an hour later. A session that waits over 30 minutes for one command writes nothing and counts as idle. |
| Steps | Lock, stop when today's run is done, skip while a Claude session is active, fetch the kit, stop when nothing is new, else run `install.sh` with no terminal. |
| Never | Uses `sudo`. Node, gh and base package bumps stay manual: the checks say when (step 5 above). |
| Never | Runs local commits: when your `main` in `~/agent-stack` has commits not on GitHub, it stops and logs it. |
| Never | Touches your repos. Run `agent-project-init` in a repo yourself (step 7 above). |
| Deploy key | Remembers `--no-push-key` when you turn it on with that flag. |
| Log | `~/.local/state/agent-stack/update.log` (an update cuts it to the last 1,000 lines when it is over 2,000). Last result: `~/.local/state/agent-stack/last-update`. Why the last run was skipped: `agent-stack-update --status`, line `last skip` (gone after the next run that is not skipped). |
| Alerts | The checks warn when the last run failed, or when no run worked for 8 days (a session always active). Then run `agent-stack-update --run --force` when no session is active: it ignores the activity check and the once-a-day limit. |
| Logged out | A systemd user timer runs only while you are logged in, unless lingering is on. `--enable` tries `loginctl enable-linger`; if that fails, ask root to run it once for you. |

Trade-off: whatever is merged to `main` reaches your servers within a day, at the first hourly try with 30 idle minutes, also in the daytime. `main` needs a PR and green CI, so the risk is low, but keep auto-update off on a server where you want to read every change first, and use the canary step 8 there.

### Failure reports

When an install or update fails, the server keeps a short summary and sends it as a GitHub issue on the kit repo when `gh` is logged in. The same failure again (same step, distro and kit commit) adds a comment to the open issue.

| Item | Detail |
|---|---|
| Sent | Step, exit code, message, file and line, distro, CPU, kit commit, tool versions. No logs. Home path, user and host name, token-like values are removed. |
| Repo is public | Anyone can read the issue. The `gh` account that sends it is shown. |
| Turn off | `~/agent-stack/install.sh --no-report` (kept until `--report`), or `AGENT_STACK_REPORT=0` for one run |
| Check | `agent-stack-report status`, `agent-stack-report show` (what would be sent) |
| No gh login | The summary waits in `~/.local/state/agent-stack/reports/`; the next run sends it, or `agent-stack-report send` |

### Roll back

One server:

1. Turn off auto-update: `agent-stack-update --disable`. Left on, its next run installs `main` again, and the bad version with it. It stays off until you turn it on.
2. Find the last good commit: `git -C ~/agent-stack log --oneline -10`.
3. Run that version: `cd ~/agent-stack && git switch -q --detach <sha> && bash bootstrap.sh`.
4. To go back to normal, when `main` is good again: `~/agent-stack/install.sh` (it switches back to `main`), then `~/agent-stack/install.sh --auto-update` if the server had it on.
5. A single settings file: copy it back from the newest `~/.claude/backup-agent-stack-*` folder.

Every server (maintainer):

1. Undo the bad commit on `main` with a new commit: `git revert <sha>` on a branch, a PR, green `gate`, squash merge. Never rewrite `main`: servers only fast-forward.
2. Servers with auto-update take the revert like any other version, by the next day. Sooner: `agent-stack-update --run --force` on the server, when no session is active.
3. The other servers: `~/agent-stack/install.sh`. A server you rolled back by hand: step 4 above.

A repo: revert the commit that `agent-project-init` made.

## Part 2: kit maintainers

### Bump pins

1. Check upstream. Tags: `git ls-remote --tags --refs https://github.com/<owner>/<repo>`. Node: `https://nodejs.org/dist/index.json`. npm: `npm view <pkg> version time`. PyPI: `https://pypi.org/pypi/<pkg>/json`. Gems: `https://rubygems.org/api/v1/versions/<gem>/latest.json`. Untagged repos (diagram-design, Trail of Bits, icm-architect): compare `git ls-remote <url> HEAD` with the pinned SHA.
2. Take a version only when it is at least 3 days old (same rule as Renovate `minimumReleaseAge`). A newer one waits: write the date it can go in, in the pin comment. The bridge of `agent-mcp-share` is pinned in `mcp-share.sh` (`PROXY_V`); after a bump run `tests/mcp-share-test.sh` with that version on PATH.
3. Check the release really has the files: binaries for every CPU and libc, a checksum file (fnox has none: hash the assets, check with `gh attestation verify`), Python wheels for every distro in CI.
4. Read the changes of plugins and skills (hooks run on every session). Look for new hooks, network calls or changed flag files.
5. Edit the pin and sha256 at the top of `bootstrap.sh` or `project-init.sh`. Update the version in `README.md` (stack table), `01-prereqs.md` and `02-install.md`.
6. Test: `bash -n` and `shellcheck -S warning` on scripts (CI pins shellcheck 0.12.0 by sha256; use the same version), `zizmor` on workflows, `tests/*-test.sh`, one fresh and one upgrade container run (`04-verify.md` part D: `tests/distro.sh` does both).
7. Open a PR. Wait for the `distro-install` `gate` job (it covers lint and the install jobs that run on a PR; openSUSE Tumbleweed runs only on Mondays and by hand, so start `distro-install` by hand for a change to the package or install steps; Markdown-only PRs outside the rule files skip the rest). Squash-merge.
8. Servers with auto-update take it by the next day, once Claude is idle for 30 minutes. Tell the other owners to run `~/agent-stack/install.sh`. A Node, gh or base package bump needs `--install-prereqs` on every server: say so in the PR.

Repos keep their own pins (Playwright, axe, Style Dictionary and so on in their files): Renovate updates those.

### Pin rules

| Kind | How it is pinned | Who updates it |
|---|---|---|
| Binaries (gh, Node, gitleaks, osv-scanner, opengrep, lefthook, fnox, forge) | Version + sha256 per CPU (and libc for opengrep, fnox) | You, by PR |
| RTK | Tag + sha256 of its install script (`RTK_REF`, `RTK_INSTALL_SHA`) | You, by PR |
| Python tools (graphify CLI, zizmor, Pillow, mcp-proxy) | Version (`GRAPHIFY_PY`, `ZIZMOR_PY`, `PILLOW_PY`; `PROXY_V` in `mcp-share.sh`) | You, by PR |
| Plugins with tags (superpowers, ponytail, i-have-adhd) | Tag | You; bootstrap re-pins the marketplace on servers |
| Plugins and skills without tags (diagram-design, Trail of Bits, icm-architect) | Full 40-char commit SHA | You, by hand |
| Copied skills (mattpocock, ECC, graphify: `GRAPHIFY_REF`, same version as `GRAPHIFY_PY`) | Tag | You |
| Repo tools (`project-init.sh`) | Version | You for new repos; Renovate inside repos |
| GitHub Actions | Commit SHA | Renovate |
