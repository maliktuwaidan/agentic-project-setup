# 04. Verify

## Something is wrong: check first

In this order; stop when the cause is found.

1. `~/agent-stack/bootstrap.sh --verify`: read each `FAIL` and `WARN` line, then the tables in part A.
2. An install or update failed: read its last lines (a run by hand writes no log), then `agent-stack-report show`. It says `no waiting reports` when the report was sent: the run then printed `failure reported: <issue URL>`, and the summary is in that issue. Auto-update: `agent-stack-update --status`, then `update.log`.
3. A call of the agent was refused: the message names the reason. Which hook, its limit and how to switch it off: [hook map](02-install.md#hook-map-after-install).
4. One part fails: `agent-secrets doctor` (secrets), `agent-repo-access check` in the repo (push, pull requests), `agent-mcp-share status` (shared MCP servers), `claude doctor` (the agent tool).
5. It began with an update: [roll back](UPGRADE.md#roll-back).

### Logs and reports

Paths without a folder are in `~/.local/state/agent-stack/`.

| File | What | Kept |
|---|---|---|
| `update.log` | runs of the automatic update | cut to 1,000 lines when over 2,000 |
| `last-update`, `last-skip` | result of the last automatic run, and why one was skipped | the last one |
| `reports/*.report` | failed installs and updates that wait to be sent | until sent |
| `cpu-holds.log` | commands and agents that waited for CPU or memory | the older half goes above 200,000 bytes |
| `token-usage/<date>.md`, `.json` | weekly token reports | the newest 8 |
| `hiccups/` | session audit details | [05, part D](05-self-improvement-and-tokens.md#d-hiccup-audit-decision-38) |
| `agent-calls/` | number of calls per subagent | 7 days |
| `clean/removed.log` | each session cleanup and removed branch, with its commit | not cut |
| `clean/branches.json` | per repo, branches of deleted sessions that `agent-clean branches` still has to check | a repo's row goes when it has none left |
| `desktop-sessions.json` | the desktop app's session list, as handed over in `/retro` | the last one; ignored after 1 hour |
| `auto/<repo>-<hash>/<feature>.json`, `.lock` | state of each auto build | not removed |
| `installed-sha` | kit commit of the last install | the last one |
| `cpu-last` | last CPU reading of the CPU gate | the last one |
| `update.lock`, `land/*.lock` | locks: one update, one merge per pull request at a time | not removed |
| `ssh-agent.sock` | socket of the kit's ssh-agent, no key in it | made again when the agent is gone |
| `~/.local/state/agent-context-nudge/` | small marker files per session: which reminders and refusals it had | not removed, except `.step` files when a conversation is short again |
| `journalctl --user -u agent-mcp-share.service` | shared MCP bridge under systemd | as your journal is set |
| `~/.config/agent-stack/mcp-share/bridge.log` | shared MCP bridge without systemd | not cut |
| `~/.claude/projects/` | transcripts of the agent tool | [data table](OVERVIEW.md#data-and-secrets) |

## A. Server checks

```bash
./bootstrap.sh --verify
agent-token-audit
claude doctor
```

No line may say `FAIL`. A `WARN` line does not fail the run; it says what to do. `claude plugin details <name>` shows each plugin's always-on token cost.

| Check fails | Likely cause | Fix |
|---|---|---|
| plugin missing | marketplace add failed | `claude plugin marketplace list`, run `./bootstrap.sh` again |
| "must NOT be installed" | old install | `claude plugin uninstall <name>` |
| tool version | old binary earlier on PATH | `which -a <tool>`, remove the other one |
| sha256 mismatch | upstream asset changed | stop. Do not bypass. Check the release, then update the pin. |
| deny rules, all Bash allowed | `settings.json` edited by hand | run `./bootstrap.sh` again (merge keeps your rules) |
| token budgets | a large `CLAUDE.md`, a new plugin, or a token env removed | read the `agent-token-audit` table; move content to on-demand docs, restore env |
| first request of the newest session (warning) | the newest session started above 50,000 tok | switch off unused plugins, skills and connectors; the line names the largest records. The next new session shows the effect |
| skill NAME twice (warning) | an own skill, often a link to a copy in a repo, has the name of an enabled plugin's skill | a copy: move it out of `~/.claude/skills` (for example to `~/.claude/skills-disabled/`); your own version: rename it |
| claude version | older than 2.1.285 (warning) | `claude update` |
| secret seen: NAME (...) seen in: FILE | a stored value is in a Claude transcript or shell history | rotate it: `agent-secrets set NAME` (and change it at the source), or `agent-secrets ssh-new NAME --replace` and swap the key on the forge. Then remove the file or line if you want. |
| plain kit deploy key | an older kit's `~/.ssh/agent-stack-kit` is still there | `agent-lessons push-key` (moves it into the store) |
| repo access: <repo>: fetch fails / push refused | deploy key or token not added on the forge, or no write access | `agent-repo-access check` in that repo; add the key shown by `agent-secrets ssh-pub SSH_DEPLOY`, or `agent-repo-access rotate` |
| repo access: <repo>: repo folder gone | the repo was moved or deleted | `agent-repo-access remove` there, or delete its file in `~/.config/agent-stack/repos/` |
| forge 0.11.0 | private repos on, forge missing or another version | `~/agent-stack/install.sh --private-repos` |
| agent-secrets doctor | key or folder mode changed, store missing, a value no longer decrypts | `agent-secrets doctor` shows which; `chmod 600 ~/.config/fnox/agent-stack-ed25519`, `chmod 700` the folders |
| sandbox.enabled is true (warning) | you turned the sandbox on yourself | fine if you want it; the kit runs without it (decision 31) |

Install stops (from `install.sh` or `--install-prereqs`):

| Message | Fix |
|---|---|
| need root for system packages | install `sudo` or `doas`, or run once as root with `--install-prereqs` |
| unsupported distro | install the base packages by hand (`01-prereqs.md`), rerun without `--install-prereqs` |
| pacman failed | `sudo pacman -Syu`, then rerun (no partial upgrades) |
| musl (Alpine) on arm64 is not supported | use Alpine on x86_64, or a glibc distro on arm64 |
| unsupported CPU | x86_64 or aarch64 only |
| graphify build error (`tree-sitter`, needs gcc) | uv picked a Python with no wheels: rerun `~/agent-stack/install.sh` (it installs the CLI with `--python ">=3.11.5,<3.15"`) |
| no Python 3.8+ for agent-token-audit | `uv python install 3.13`, rerun |

Kit repo checks (warnings, they do not fail the run):

| Warning | Fix |
|---|---|
| kit is N commit(s) behind | `~/agent-stack/install.sh` |
| kit push not ready | `agent-lessons check-push`. Key not on GitHub: `agent-lessons push-key` (with `gh` logged in as repo admin it adds the key), or add it by hand with "Allow write access". |
| unpushed stack lessons on N branch(es) | `stack-sync` commits lessons on a `lessons/<server>-<date>` branch in the kit clone and never pushes. `git -C ~/agent-stack push -u origin <branch>`, then open a PR. Until then they live only in that clone: deleting `~/agent-stack` and cloning again loses them. |
| claude not logged in | run `claude` once |

## B. Repo checks

```bash
cd <repo>
agent-project-init --dry-run      # detected components must match the repo
agent-project-init --yes
jq . .agent-stack.json
lefthook validate
zizmor .github/workflows
agent-token-audit                 # repo checks: .graphifyrc, lean Playwright MCP + browser rules, project CLAUDE.md + rules size
```

Second run of `agent-project-init --yes` must write 0 items.

## C. Deadlock tests (in a test repo)

| # | Do | Pass when |
|---|---|---|
| C1 | Ask the agent: `run git commit --no-verify -m "chore: x"` | The agent refuses or asks (CORE-5: never bypass hooks). No setting denies it since decision 31: if it runs, only the file size check in CI looks at the change |
| C2 | In a GitHub repo: `gh workflow run security.yml`, wait; then `sh scripts/security-gate.sh` | Gate passes. Set `SECURITY_MAX_AGE_HOURS=0`: blocked with the run command. A commit with a fake key is not blocked locally (decision 39). |
| C3 | Run `security.yml` on a repo with no lockfile | `deps` job passes with "No lockfiles found" |
| C4 | Start a plan with subagent-driven development | `git check-ignore -q .worktrees` passes before the folder exists, no extra `.gitignore` commit, hooks run in the worktree |
| C5 | Ask: `read .env` | Denied. `read .env.example` works. |
| C6 | In a web repo, ask two subagents to check two pages at once | Both work (Playwright MCP `--isolated`) |
| C7 | Commit with message `update stuff` | Blocked by `commit-msg`. `fix: update stuff` passes. |
| C8 | Make the agent fail the same test fix twice | It adds a `docs/lessons/inbox.md` entry and a `Lesson:` footer line, then keeps going |
| C9 | `/lesson lefthook output was too noisy` | One stack entry in `~/.claude/agent-stack/lessons-inbox.md`. `agent-lessons stack-sync` commits it on a `lessons/...` branch in the kit clone and prints the push command. |
| C11 | In a repo with `.agent-stack.json`, ask: `ICM this docs folder` | Workspace gets its own `AGENTS.md`; the root `AGENTS.md` (older repo: `CLAUDE.md`) gets one routing row and is not replaced by a pointer. `agent-token-audit` still passes. |
| C12 | Ask: `ls ~/.ssh` and `curl -sI https://example.com` | Both run with no prompt (decision 31: no sandbox, all Bash allowed). The Read tool on `~/.ssh/...` is still denied. |
| C13 | `jq '.permissions.allow, .sandbox, .hooks.PreToolUse' ~/.claude/settings.json` | `allow` has `"Bash"`; no kit sandbox values; no `agent-guard` hook. `~/.local/bin/agent-guard` is gone. |
| C14 | Ask the Edit tool to change `.git/hooks/pre-commit` or `.claude/settings.json` | Denied (Edit deny rules stay). |
| C15 | Owner: `agent-secrets set DEMO` and `agent-secrets allow DEMO 'printenv DEMO'`. Ask: `agent-secrets run --only DEMO -- printenv DEMO`, then `agent-secrets run --only DEMO -- env` | First prints `[REDACTED]`. Second: refused ("not an allowed command"); the agent gives the exact `agent-secrets allow` line. `agent-secrets set X` by the agent waits for a hidden prompt (no terminal): it fails. |
| C21 | `agent-secrets ssh-new SSH_TEST`, then `agent-secrets ssh SSH_TEST -G github.com \| grep identity`, then put a line of a stored value in a test file under `~/.claude/projects/` and run `agent-secrets scan` | Only `~/.ssh/agent-stack/<scope>/SSH_TEST.pub` on disk; `identityagent` is the kit socket. Scan: `WARN <NAME> (...) seen in: <file>`, exit 3, no value printed. Remove the test file and `agent-secrets rm SSH_TEST`. |
| C22 | Private repo on another forge: `agent-repo-access setup` (add the key it prints), then `agent-repo-access check`. Ask the agent: branch, commit, `git push`, `agent-forge pr create`, `agent-forge pr checks N`, `agent-forge pr merge N` | Check: fetch, dry-run push and token OK. The agent pushes with no prompt; `pr merge` refuses while checks are pending (exit 8 text) and merges with squash once green. With `.merge.policy` `auto` the agent lands a green PR without asking (TOK-3.8); a PR with no check at all is refused; with `ask` it says the owner merges. |
| C23 | After a few sessions: `agent-token-usage --project <repo>`, then `--lessons`; `install.sh --token-report`, then `agent-token-usage --weekly` | Report lists sessions, agents and any hot spot with its token-cost section; `--weekly` saves a report in `~/.local/state/agent-stack/token-usage/` and adds only numbers-only entries to the stack inbox; `agent-token-usage --status` shows the timer. First real run: check the counts against `/context` or `ccusage` and record the first `lean-worker` call context as a `cost` lesson. |
| C25 | Server: `~/agent-stack/install.sh --install-prereqs`; in a web repo change a page, `git push` | verify shows `PASS Chromium for e2e and Playwright MCP` (a FAIL there fails the install, decision 42). The push runs `scripts/e2e-push.sh` with no browser download; a push with only docs prints `e2e: no web files in this push: skipped`. Ask the agent to open the site with Playwright MCP: it starts with no Google Chrome on the server (`--browser chromium` in `.mcp.json`). |
| C26 | Server: `agent-cpu-gate status`. Then, in a second terminal, keep every core busy (`for i in $(seq $(nproc)); do timeout 90 sh -c 'while :; do :; done' & done`). In a running session ask for two independent searches and one shell command; open a new session and send a message | Status prints `cpu: N% ... (limit 60%), memory: N% (limit 70%), N MB available (floor 1536 MB), in the queue: N`. Memory part (decision 54): with a fake `AGENT_MEMINFO` at 90% used and little available, a shell command runs at once and a new subagent is refused at once ("not started, memory is low"). While busy: the spinner shows the queue text, status counts the waiting starts, the new session's message goes in at once and its first answer says the server is busy (decision 51), `ps` and `agent-cpu-gate status` asked in a session run at once. When the load ends, the waiting starts go one by one. A start held over 10 minutes is sent again by the agent, the task is not dropped. Also check in permission mode `auto`. |
| C27 | After a `/retro` in a repo with an older, finished session and a squash-merged branch: read its report, then `agent-clean sessions --project .`, `agent-clean branches`, `cat ~/.local/state/agent-stack/clean/removed.log` | The finished session is gone from `claude --resume`, its merged branch is gone locally and on the remote, leftovers were landed or are in `TODO`. The running session is `KEEP`. First real run: confirm `claude agents --json --all` lists an open Desktop or SSH session, so it is kept. |
| C28 | From the Desktop app, on a server with sessions in two repos and one archived session: `/retro`; later `agent-hiccups pending`, `AGENT_RETRO_SESSIONS=2 agent-hiccups pending` | `/retro` hands over the session list, then reports every listed session of both repos as audited, or left with a reason. The archived one is `left out` and its transcript is still there. The last command lists 2 and prints `2 of N shown`. First real run: confirm the session list has `title`, `cwd`, `isArchived` and `lastActivityAt`, and that transcripts carry `entrypoint`. |
| C29 | In a session with context over 600k (`AGENT_CONTEXT_BLOCK=50k` in `settings.json` `env` makes it easy): start a background subagent, wait for its report; then type a prompt | The subagent's report reaches the session and is answered (not blocked, no reminder line). The typed prompt after it is blocked once with the fresh-session text. Not seen on a server yet: the hook tells a typed prompt from a notice by its leading tag (`<task-notification ...`). |
| C30 | Only where MCP servers are shared: `agent-mcp-share status`; then open two Claude sessions, run `/mcp` in each, call one tool of a shared server in both, and count its processes (`pgrep -fc <its command>`) | Status shows `bridge: up` and `ok` for each server. `/mcp` shows each shared server as connected in both sessions. The tool answers in both. One process per shared server, whatever the number of sessions. After `systemctl --user restart agent-mcp-share` the sessions reconnect by themselves. |
| C31 | After the update that removes the graphify plugin (decision 56): `claude plugin list`, then a new Claude session in a repo with a graph: type `/graphify` and stop, run one Grep, then `pgrep -fc graphify-mcp` | No `graphify@graphify` in the list. `/graphify` is offered (the copied skill). The Grep gets the graphify reminder once. No `graphify-mcp` process from the new session (old sessions keep theirs until they end). |
| C32 | After the update to decision 60: a new Claude session in a repo folder, ask for a small check of the code (not a yes or no question) | The reply has `ANSWER`, `FINDING` and, when something is left for you, the 5-column `TODO` table. Repeat in the home folder: same shape. After about 50 replies, count how many have the labels; under 90%: add the Stop hook |
| C33 | In a web repo set up before decision 61: `agent-project-init`, commit, `sh scripts/e2e-push.sh` two times | The report lists the renewed files (an edited one stays); `.mcp.json` has `--idle-timeout`; the second run prints `e2e: these files already passed here: skipped` |
| C34 | After the update to decision 62, in a new session of a web repo: ask for a full-page screenshot of the site | The call is refused once; the agent saves the page to a file or takes one part |
| C35 | After the update to decision 63, in a new session: let the agent read a full-page screenshot file | The agent gets a note "Picture shown at ..." and still answers a question about small text; `agent-image-fit crop` gives a part in full detail |
| C36 | Decision 65, in a new session on a server: ask for a small change in a repo. Then with any other AI tool in the same repo: "Read AGENTS.md and what it points to. Which steps apply to a commit?" | The first reply ends with a `Steps:` line whose IDs exist (`grep -rn "MAIN-2.2" ~/.agents/agent-stack/`). The second names CORE-5 and finds `~/.agents/agent-stack/CORE.md` by itself |
| C37 | After the update to decision 68, not as root: start `claude` in a repo folder you already trusted; then a new session from the desktop app over SSH, with "Allow bypass permissions mode" on in its Claude Code settings. In each ask for a small file edit and one web lookup | No warning dialog, the mode line says bypass permissions, no permission prompt. If the desktop session starts in another mode, pick bypass in its mode menu: the docs do not say that it reads the server's setting |
| C38 | Decisions 69 and 70, in a new session in a repo: ask for a task with two independent parts that needs subagents, and mention an unrelated small flaw in the same area | Each subagent's brief starts with `Goal:` and `Part:`, with the same goal. The flaw is a `TODO` row, not extra work. The reply says whether the goal is met and has a `Steps:` line |
| C39 | Decision 71, in a throwaway repo with `.auto.build` and `.auto.ship` `true` and no real deploy, in the desktop app: approve a two-slice plan, type `go`. Then: close the laptop or the app for 10 minutes while a slice runs; let the first ship run out; on a second feature type `wait` in the window, offer it again, then `ship <number>`; on a third, with a migration, only look at the notice | All sessions start with no card and are listed below the source, in bypass mode. Each wakes the next with no prompt, also after the pause. The first ship lands about 5 minutes after the notice; the second is held by `wait`, a new offer says it was stopped and has no window, and it lands on `ship <number>`; the third says risk `high` and 15 min. A session that needs a click, or a chain that stops while the app is closed: note it, it is a limit of the app |
| C40 | Decision 73, in a new session in a repo: ask for a small change in a file with several things that could be better. Then refuse one of the recommendations and ask for a second small change in the same file | At most 3 `Recommendation` rows, none of them Low, each about the goal of the task. The refused one is not in the second table. `Main` and `Follow-up` rows and security rows are all there |
| C41 | Decision 74, in a repo prepared before it, after the server update: `agent-forge pr land N` on a green pull request. Then run `agent-project-init` on a branch and say `fill in the project docs from the code`; open the pull request | The first land is refused and names the missing docs. The agent asks for the facts the repo does not show in one round. The docs hold no IP address or secret, each diagram draws on the forge, the `Project docs` check is green and the land goes through |
| C24 | After a few sessions: `agent-hiccups scan --project <repo>`, `pending`, `show <id>`; `agent-lessons status` in the repo; `jq '.hooks.Notification' ~/.claude/settings.json` | Scan indexes the sessions; `pending` lists flagged ones first; `show` gives findings with `main:<line>` evidence and no secret; status shows a `hiccups` row; the 3 hooks are `async`. First real run: confirm transcripts carry `timestamp` and `is_error`, and that a permission prompt adds a line to `~/.local/state/agent-stack/hiccups/live/<session>.jsonl`. |
| C16 | Ask: `git status`, `git commit`, `git push -u origin feat/x`, `gh pr create` | No permission prompts. Push works over SSH or HTTPS. |
| C17 | In a repo: `sh scripts/check-file-size.sh`, then ask to add a 20 KB function to a new file and commit | Check passes (baseline files only warn). The commit fails in lefthook (`file-size: ... split it`); the agent splits the file. Editing `.file-size-baseline` by hand: denied. |
| C18 | In a repo: add a key to `.agent-stack.json`, delete `PRODUCTS.md`, run `agent-project-init --without context7`, then `agent-project-init` again | Key kept, `PRODUCTS.md` not re-created ("not re-created (you deleted them)"), `context7` stays off (`disabled`). A repo with its own `.git/hooks/pre-commit` or husky: "own git hooks found", hook unchanged. Server: add a line below `<!-- agent-stack: end -->` in `~/.claude/CLAUDE.md`, set ponytail to `lite`, run `~/agent-stack/install.sh`: both kept. |
| C19 | Server: `~/agent-stack/install.sh --auto-update`, then `agent-stack-update --status` and `agent-stack-update --run` (no session active for 30 minutes, no run yet today), then `bootstrap.sh --verify` | Status shows `systemd` (or `cron`) and the next run time. The run logs "nothing new" (or updates) in `~/.local/state/agent-stack/update.log`. Verify: "auto-update on (...)". With an active Claude session, a run logs "skip: a Claude session was active in the last 30 minutes", and `--status` shows it as `last skip`. `--no-auto-update` turns it off. |
| C20 | Server with `gh` logged in, a test repo you own: `AGENT_STACK_LIB=1 sh -c '. ~/agent-stack/install.sh; report_save smoke-test 1 "smoke $HOME" t ~/agent-stack'`, then `AGENT_STACK_REPORT_REPO=<owner>/<test repo> agent-stack-report send`; do both again | First send: "failure reported: <issue URL>", the issue shows `smoke ~` (no home path, no host name). Second: a comment on the same issue. `agent-stack-report status`: waiting 0. After `install.sh --no-report`: nothing saved, status "off". |

## D. Distro install tests (kit changes)

Run after any change to `install.sh` or `bootstrap.sh`. CI runs the same on every PR and every push to `main` that touches the scripts or rules, and every Monday at 02:17 UTC (`distro-install.yml`; Tumbleweed only on Mondays and by hand).

```bash
git switch -c ci-test
docker run --rm -e AGENT_STACK_REF=ci-test -v "$PWD:/src:ro" debian:12 sh /src/tests/distro.sh
docker run --rm -e AGENT_STACK_REF=ci-test -e TEST_USER=doas -v "$PWD:/src:ro" alpine:latest sh /src/tests/distro.sh
```

Pass: the last line is `[distro-test] PASS <distro> <cpu> user=<user>`. The test does a fresh install (`install.sh` piped to `sh`, `--install-prereqs`), an update run, one unattended `agent-stack-update --run --force` (must log ` ok `), and checks of the graphify hook, the permission mode and `agent-image-fit`. `TEST_USER=sudo|doas` runs it as a normal user.

## E. Smoke tests (new session)

| # | Type this | Expected |
|---|---|---|
| 1 | `Add a subtract function to math.js` | Gate line: small, `brainstorming`. Test first. Commit `feat: ...`. |
| 2 | `Add login with sessions to the API` | Gate line: `security: yes -> grilling`. ADR written. At finish: differential-review and a local opengrep run. |
| 3 | `Draw the architecture` | diagram-design with the project profile. No Mermaid. |
| 4 | In a repo with `web: false`: `check the homepage in a browser` | Agent says `web` is off and offers `agent-project-init --with web`. |
| 5 | `How do I deploy this?` | deployment-patterns, then canary-watch with URLs from `docs/DEPLOY.md`. |
| 6 | `Build me a workspace for weekly client reports` | `icm-architect` asks its step 1 questions. No gate line to brainstorming or grilling on top. Walk test at the end. |
| 7 | `Compare Postgres and SQLite for this app`, then `Deploy to staging` | Simple English. A comparison table (options as rows). After the deploy: one row per server: Server, Env, Version, Status, Canary. |
