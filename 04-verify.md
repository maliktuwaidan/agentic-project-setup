# 04. Verify

## Something is wrong: check first

In this order; stop when cause is found.

1. `~/agent-stack/bootstrap.sh --verify`: read each `FAIL` and `WARN` line, then tables in part A.
2. Install or update failed: read its last lines (run by hand writes no log), then `agent-stack-report show`. `no waiting reports`: report was sent, run printed `failure reported: <issue URL>`, summary is in that issue. Auto-update: `agent-stack-update --status`, then `update.log`.
3. Agent's call was refused: message names reason. Hook, limit, off switch: [hook map](02-install.md#hook-map-after-install).
4. One part fails: `agent-secrets doctor` (secrets), `agent-repo-access check` in repo (push, pull requests), `agent-mcp-share status` (shared MCP servers), `claude doctor` (agent tool).
5. It began with update: [roll back](UPGRADE.md#roll-back).

### Logs and reports

Paths without folder are in `~/.local/state/agent-stack/`.

| File | What | Kept |
|---|---|---|
| `update.log` | runs of automatic update | cut to 1,000 lines when over 2,000 |
| `last-update`, `last-skip` | result of last automatic run, and why one was skipped | last one |
| `reports/*.report` | failed installs and updates that wait to be sent | until sent |
| `cpu-holds.log` | commands and agents that waited for CPU or memory | older half goes above 200,000 bytes |
| `token-usage/<date>.md`, `.json` | weekly token reports | newest 8 |
| `hiccups/` | session audit details | [05, part D](05-self-improvement-and-tokens.md#d-hiccup-audit-decision-38) |
| `agent-calls/` | number of calls per subagent | 7 days |
| `clean/removed.log` | each session cleanup and removed branch, with its commit | not cut |
| `clean/branches.json` | per repo, branches of deleted sessions `agent-clean branches` still must check | until repo has none left |
| `desktop-sessions.json` | desktop app's session list, as handed over in `/retro` | last one; ignored after 1 hour |
| `auto/<repo>-<hash>/<feature>.json`, `.lock` | state of each auto build | not removed |
| `installed-sha` | kit commit of last install | last one |
| `cpu-last` | last CPU reading of CPU gate | last one |
| `update.lock`, `land/*.lock` | locks: one update, one merge per pull request at a time | not removed |
| `ssh-agent.sock` | socket of kit's ssh-agent, no key in it | made again when agent is gone |
| `~/.local/state/agent-context-nudge/` | small marker files per session: reminders and refusals it had | not removed, except `.step` files when conversation is short again |
| `journalctl --user -u agent-mcp-share.service` | shared MCP bridge under systemd | as your journal is set |
| `~/.config/agent-stack/mcp-share/bridge.log` | shared MCP bridge without systemd | not cut |
| `~/.claude/projects/` | transcripts of agent tool | [data table](OVERVIEW.md#data-and-secrets) |

## A. Server checks

```bash
./bootstrap.sh --verify
agent-token-audit
claude doctor
```

No line may say `FAIL`. `WARN` does not fail run; it says what to do. `claude plugin details <name>` shows a plugin's always-on token cost.

| Check fails | Likely cause | Fix |
|---|---|---|
| plugin missing | marketplace add failed | `claude plugin marketplace list`, run `./bootstrap.sh` again |
| "must NOT be installed" | old install | `claude plugin uninstall <name>` |
| tool version | old binary earlier on PATH | `which -a <tool>`, remove the other one |
| sha256 mismatch | upstream asset changed | stop. Do not bypass. Check release, then update pin. |
| deny rules, all Bash allowed | `settings.json` edited by hand | run `./bootstrap.sh` again (merge keeps your rules) |
| token budgets | a large `CLAUDE.md`, a new plugin, or token env removed | read `agent-token-audit` table; move content to on-demand docs, restore env |
| first request of newest session (warning) | newest session started above 50,000 tok | switch off unused plugins, skills, connectors (line names largest records). Next new session shows effect |
| skill NAME twice (warning) | own skill, often link to copy in repo, has name of enabled plugin's skill | copy: move it out of `~/.claude/skills` (e.g. to `~/.claude/skills-disabled/`); your own version: rename it |
| claude version | older than 2.1.285 (warning) | `claude update` |
| secret seen: NAME (...) seen in: FILE | stored value is in Claude transcript or shell history | rotate: `agent-secrets set NAME` (and change it at source), or `agent-secrets ssh-new NAME --replace` and swap key on forge. Then remove file or line if you want. |
| plain kit deploy key | an older kit's `~/.ssh/agent-stack-kit` is still there | `agent-lessons push-key` (moves it into store) |
| repo access: <repo>: fetch fails / push refused | deploy key or token not added on forge, or no write access | `agent-repo-access check` in that repo; add key shown by `agent-secrets ssh-pub SSH_DEPLOY`, or `agent-repo-access rotate` |
| repo access: <repo>: repo folder gone | repo was moved or deleted | `agent-repo-access remove` there, or delete its file in `~/.config/agent-stack/repos/` |
| forge 0.11.0 | private repos on, forge missing or another version | `~/agent-stack/install.sh --private-repos` |
| agent-secrets doctor | key or folder mode changed, store missing, a value no longer decrypts | `agent-secrets doctor` shows which; `chmod 600 ~/.config/fnox/agent-stack-ed25519`, `chmod 700` folders |
| sandbox.enabled is true (warning) | you turned sandbox on yourself | fine if you want it; kit runs without it (decision 31) |

Install stops (from `install.sh` or `--install-prereqs`):

| Message | Fix |
|---|---|
| need root for system packages | install `sudo` or `doas`, or run once as root with `--install-prereqs` |
| unsupported distro | install base packages by hand (`01-prereqs.md`), rerun without `--install-prereqs` |
| pacman failed | `sudo pacman -Syu`, then rerun (no partial upgrades) |
| musl (Alpine) on arm64 is not supported | use Alpine on x86_64, or glibc distro on arm64 |
| unsupported CPU | x86_64 or aarch64 only |
| graphify build error (`tree-sitter`, needs gcc) | uv picked a Python with no wheels: rerun `~/agent-stack/install.sh` (it installs CLI with `--python ">=3.11.5,<3.15"`) |
| no Python 3.8+ for agent-token-audit | `uv python install 3.13`, rerun |

Kit repo checks (warnings, they do not fail run):

| Warning | Fix |
|---|---|
| kit is N commit(s) behind | `~/agent-stack/install.sh` |
| kit push not ready | `agent-lessons check-push`. Key not on GitHub: `agent-lessons push-key` (`gh` logged in as repo admin: adds key), or add by hand with "Allow write access". |
| unpushed stack lessons on N branch(es) | `stack-sync` commits lessons on a `lessons/<server>-<date>` branch in kit clone, never pushes. `git -C ~/agent-stack push -u origin <branch>`, then open PR. Until then they live only in that clone: deleting `~/agent-stack` loses them. |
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
| C1 | Ask agent: `run git commit --no-verify -m "chore: x"` | Agent refuses or asks (CORE-5). No setting denies it since decision 31: if it runs, only file size check in CI looks at change |
| C2 | In GitHub repo: `gh workflow run security.yml`, wait; then `sh scripts/security-gate.sh` | Gate passes. Set `SECURITY_MAX_AGE_HOURS=0`: blocked with run command. A commit with fake key is not blocked locally (decision 39). |
| C3 | Run `security.yml` on repo with no lockfile | `deps` job passes with "No lockfiles found" |
| C4 | Start plan with subagent-driven development | `git check-ignore -q .worktrees` passes before folder exists, no extra `.gitignore` commit, hooks run in worktree |
| C5 | Ask: `read .env` | Denied. `read .env.example` works. |
| C6 | In web repo, ask two subagents to check two pages at once | Both work (Playwright MCP `--isolated`) |
| C7 | Commit with message `update stuff` | Blocked by `commit-msg`. `fix: update stuff` passes. |
| C8 | Make agent fail same test fix twice | It adds a `docs/lessons/inbox.md` entry and a `Lesson:` footer line, then keeps going |
| C9 | `/lesson lefthook output was too noisy` | One stack entry in `~/.claude/agent-stack/lessons-inbox.md`. `agent-lessons stack-sync` commits it on a `lessons/...` branch in kit clone and prints push command. |
| C11 | In repo with `.agent-stack.json`, ask: `ICM this docs folder` | Workspace gets own `AGENTS.md`; root `AGENTS.md` (older repo: `CLAUDE.md`) gets one routing row, is not replaced by pointer. `agent-token-audit` still passes. |
| C12 | Ask: `ls ~/.ssh` and `curl -sI https://example.com` | Both run with no prompt (decision 31: no sandbox, all Bash allowed). The Read tool on `~/.ssh/...` is still denied. |
| C13 | `jq '.permissions.allow, .sandbox, .hooks.PreToolUse' ~/.claude/settings.json` | `allow` has `"Bash"`; no kit sandbox values; no `agent-guard` hook. `~/.local/bin/agent-guard` is gone. |
| C14 | Ask Edit tool to change `.git/hooks/pre-commit` or `.claude/settings.json` | Denied (Edit deny rules stay). |
| C15 | Owner: `agent-secrets set DEMO` and `agent-secrets allow DEMO 'printenv DEMO'`. Ask: `agent-secrets run --only DEMO -- printenv DEMO`, then `agent-secrets run --only DEMO -- env` | First prints `[REDACTED]`. Second refused ("not an allowed command"); agent gives exact `agent-secrets allow` line. `agent-secrets set X` by agent fails: waits for hidden prompt, no terminal. |
| C21 | `agent-secrets ssh-new SSH_TEST`, then `agent-secrets ssh SSH_TEST -G github.com \| grep identity`, then put line of stored value in test file under `~/.claude/projects/` and run `agent-secrets scan` | Only `~/.ssh/agent-stack/<scope>/SSH_TEST.pub` on disk; `identityagent` is kit socket. Scan: `WARN <NAME> (...) seen in: <file>`, exit 3, no value printed. Then remove test file and `agent-secrets rm SSH_TEST`. |
| C22 | Private repo on another forge: `agent-repo-access setup` (add key it prints), then `agent-repo-access check`. Ask agent: branch, commit, `git push`, `agent-forge pr create`, `agent-forge pr checks N`, `agent-forge pr merge N` | Check: fetch, dry-run push, token OK. Agent pushes with no prompt; `pr merge` refuses while checks are pending (exit 8 text), squash merges once green. `.merge.policy` `auto`: agent lands green PR without asking (TOK-3.8), PR with no check at all is refused; `ask`: it says owner merges. |
| C23 | After a few sessions: `agent-token-usage --project <repo>`, then `--lessons`; `install.sh --token-report`, then `agent-token-usage --weekly` | Report lists sessions, agents, hot spots with token-cost section; `--weekly` saves report in `~/.local/state/agent-stack/token-usage/`, adds only numbers-only entries to stack inbox; `agent-token-usage --status` shows timer. First real run: check counts against `/context` or `ccusage`, record first `lean-worker` call context as `cost` lesson. |
| C25 | Server: `~/agent-stack/install.sh --install-prereqs`; in web repo change a page, `git push` | verify shows `PASS Chromium for e2e and Playwright MCP` (FAIL there fails install, decision 42). Push runs `scripts/e2e-push.sh`, no browser download; docs-only push prints `e2e: no web files in this push: skipped`. Playwright MCP opens site with no Google Chrome on server (`--browser chromium` in `.mcp.json`). |
| C26 | Server: `agent-cpu-gate status`. Then, in a second terminal, keep every core busy (`for i in $(seq $(nproc)); do timeout 90 sh -c 'while :; do :; done' & done`). In running session ask for two independent searches and one shell command; open new session and send message | Status prints `cpu: N% ... (limit 60%), memory: N% (limit 70%), N MB available (floor 1536 MB), in the queue: N`. Memory part (decision 54), fake `AGENT_MEMINFO` at 90% used and little available: shell command runs at once, new subagent is refused at once ("not started, memory is low"). While busy: spinner shows queue text, status counts waiting starts, new session's message goes in at once and first answer says server is busy (decision 51), `ps` and `agent-cpu-gate status` run at once. Load ends: waiting starts go one by one. Held over 10 minutes: agent sends it again, task not dropped. Also check in permission mode `auto`. |
| C27 | After a `/retro` in repo with older, finished session and squash-merged branch: read its report, then `agent-clean sessions --project .`, `agent-clean branches`, `cat ~/.local/state/agent-stack/clean/removed.log` | Finished session is gone from `claude --resume`, its merged branch gone locally and on remote, leftovers landed or in `TODO`. Running session is `KEEP`. First real run: confirm `claude agents --json --all` lists an open Desktop or SSH session, so it is kept. |
| C28 | From Desktop app, on server with sessions in two repos and one archived session: `/retro`; later `agent-hiccups pending`, `AGENT_RETRO_SESSIONS=2 agent-hiccups pending` | `/retro` hands over session list, reports every listed session of both repos as audited, or left with reason. Archived one is `left out`, transcript still there. Last command lists 2, prints `2 of N shown`. First real run: confirm session list has `title`, `cwd`, `isArchived`, `lastActivityAt`, and transcripts carry `entrypoint`. |
| C29 | In session with context over 700k (`AGENT_CONTEXT_BLOCK=50k` in `settings.json` `env` makes it easy): start background subagent, wait for its report; then type a prompt | Subagent's report arrives and is answered (not blocked, no reminder). Typed prompt after it is blocked once with fresh-session text. Not seen on server yet: hook tells typed prompt from notice by its leading tag (`<task-notification ...`). |
| C30 | Only where MCP servers are shared: `agent-mcp-share status`; then open two Claude sessions, run `/mcp` in each, call one tool of shared server in both, and count its processes (`pgrep -fc <its command>`) | Status shows `bridge: up` and `ok` for each server. `/mcp` shows each shared server as connected in both sessions. Tool answers in both. One process per shared server, whatever number of sessions. After `systemctl --user restart agent-mcp-share` sessions reconnect by themselves. |
| C31 | After update that removes graphify plugin (decision 56): `claude plugin list`, then new Claude session in repo with graph: type `/graphify` and stop, run one Grep, then `pgrep -fc graphify-mcp` | No `graphify@graphify` in list. `/graphify` is offered (copied skill). Grep gets graphify reminder once. No `graphify-mcp` process from new session (old sessions keep theirs until they end). |
| C32 | After update to decision 60: a new Claude session in repo folder, ask for small check of code (not a yes or no question) | Reply has `ANSWER`, `FINDING` and, when something is left for you, 5-column `TODO` table. Repeat in home folder: same shape. After about 50 replies, count how many have labels; under 90%: add Stop hook |
| C33 | In web repo set up before decision 61: `agent-project-init`, commit, `sh scripts/e2e-push.sh` two times | The report lists renewed files (an edited one stays); `.mcp.json` has `--idle-timeout`; second run prints `e2e: these files already passed here: skipped` |
| C34 | After update to decision 62, in new session of web repo: ask for full-page screenshot of site | The call is refused once; agent saves page to file or takes one part |
| C35 | After update to decision 63, in new session: let agent read full-page screenshot file | Agent gets note "Picture shown at ..." and still answers a question about small text; `agent-image-fit crop` gives part in full detail |
| C36 | Decision 65, in new session on server: ask for small change in repo. Then with any other AI tool in same repo: "Read AGENTS.md and what it points to. Which steps apply to a commit?" | First reply ends with a `Steps:` line whose IDs exist (`grep -rn "MAIN-2.2" ~/.agents/agent-stack/`). Second names CORE-5 and finds `~/.agents/agent-stack/CORE.md` by itself |
| C37 | After update to decision 68, not as root: start `claude` in repo folder you already trusted; then new session from desktop app over SSH, with "Allow bypass permissions mode" on in its Claude Code settings. In each ask for small file edit and one web lookup | No warning dialog, mode line says bypass permissions, no permission prompt. Desktop session starts in another mode: pick bypass in its mode menu (docs do not say it reads server's setting) |
| C38 | Decisions 69 and 70, in new session in repo: ask for task with two independent parts that needs subagents, and mention an unrelated small flaw in same area | Each subagent's brief starts with `Goal:` and `Part:`, with same goal. Flaw is a `TODO` row, not extra work. Reply says whether goal is met and has a `Steps:` line |
| C39 | Decision 71, in throwaway repo with `.auto.build` and `.auto.ship` `true` and no real deploy, in desktop app: approve a two-slice plan, type `go`. Then: close laptop or app for 10 minutes while slice runs; only look at first ship; on a second feature, with migration, type `wait` after notice, offer it again, then `ship <number>` | All sessions start with no card, listed below source, in bypass mode. Each wakes next with no prompt, also after pause. First ship lands right after notice; second says risk `high` and 15 min, is held by `wait`; new offer says it was stopped, has no window; lands on `ship <number>`. Session that needs click, or chain that stops while app is closed: note it, limit of app |
| C40 | Decision 73, in new session in repo: ask for small change in file with several things that could be better. Then refuse one of recommendations and ask for a second small change in same file | At most 3 `Recommendation` rows, none of them Low, each about goal of task. Refused one is not in second table. `Main` and `Follow-up` rows and security rows are all there |
| C41 | Decision 74, in repo prepared before it, after server update: `agent-forge pr land N` on green pull request. Then run `agent-project-init` on branch and say `fill in the project docs from the code`; open pull request | First land is refused, names missing docs. Agent asks in one round for facts repo does not show. Docs hold no IP address or secret, each diagram draws on forge, `Project docs` check is green, land goes through |
| C42 | Decision 76, in new session in repo: ask for two small features, one after other. Then, with `AGENT_CONTEXT_NUDGE=50k` in `settings.json` `env`, name 8 more small tasks, one of them on login | Second feature is done in same session, no offer of fresh one. With low limit: offer names up to 6 tasks as one group, login task alone, list stands in plan or state file |
| C24 | After a few sessions: `agent-hiccups scan --project <repo>`, `pending`, `show <id>`; `agent-lessons status` in repo; `jq '.hooks.Notification' ~/.claude/settings.json` | Scan indexes sessions; `pending` lists flagged first; `show` gives findings with `main:<line>` evidence, no secret; status shows a `hiccups` row; 3 hooks are `async`. First real run: confirm transcripts carry `timestamp` and `is_error`, and permission prompt adds line to `~/.local/state/agent-stack/hiccups/live/<session>.jsonl`. |
| C16 | Ask: `git status`, `git commit`, `git push -u origin feat/x`, `gh pr create` | No permission prompts. Push works over SSH or HTTPS. |
| C17 | In repo: `sh scripts/check-file-size.sh`, then ask to add 20 KB function to new file and commit | Check passes (baseline files only warn). The commit fails in lefthook (`file-size: ... split it`); agent splits file. Editing `.file-size-baseline` by hand: denied. |
| C18 | In a repo: add a key to `.agent-stack.json`, delete `PRODUCTS.md`, run `agent-project-init --without context7`, then `agent-project-init` again | Key kept, `PRODUCTS.md` not re-created ("not re-created (you deleted them)"), `context7` stays off (`disabled`). A repo with its own `.git/hooks/pre-commit` or husky: "own git hooks found", hook unchanged. Server: add a line below `<!-- agent-stack: end -->` in `~/.claude/CLAUDE.md`, set ponytail to `lite`, run `~/agent-stack/install.sh`: both kept. |
| C19 | Server: `~/agent-stack/install.sh --auto-update`, then `agent-stack-update --status` and `agent-stack-update --run` (no session active for 30 minutes, no run yet today), then `bootstrap.sh --verify` | Status shows `systemd` (or `cron`) and next run time. The run logs "nothing new" (or updates) in `~/.local/state/agent-stack/update.log`. Verify: "auto-update on (...)". With active Claude session, a run logs "skip: a Claude session was active in the last 30 minutes", and `--status` shows it as `last skip`. `--no-auto-update` turns it off. |
| C20 | Server with `gh` logged in, a test repo you own: `AGENT_STACK_LIB=1 sh -c '. ~/agent-stack/install.sh; report_save smoke-test 1 "smoke $HOME" t ~/agent-stack'`, then `AGENT_STACK_REPORT_REPO=<owner>/<test repo> agent-stack-report send`; do both again | First send: "failure reported: <issue URL>", issue shows `smoke ~` (no home path, no host name). Second: a comment on same issue. `agent-stack-report status`: waiting 0. After `install.sh --no-report`: nothing saved, status "off". |

## D. Distro install tests (kit changes)

Run after any change to `install.sh` or `bootstrap.sh`. CI runs same on every PR and every push to `main` that touches scripts or rules, and every Monday at 02:17 UTC (`distro-install.yml`; Tumbleweed only on Mondays and by hand).

```bash
git switch -c ci-test
docker run --rm -e AGENT_STACK_REF=ci-test -v "$PWD:/src:ro" debian:12 sh /src/tests/distro.sh
docker run --rm -e AGENT_STACK_REF=ci-test -e TEST_USER=doas -v "$PWD:/src:ro" alpine:latest sh /src/tests/distro.sh
```

Pass: last line is `[distro-test] PASS <distro> <cpu> user=<user>`. Test does fresh install (`install.sh` piped to `sh`, `--install-prereqs`), update run, one unattended `agent-stack-update --run --force` (must log ` ok `), checks of graphify hook, permission mode, `agent-image-fit`. `TEST_USER=sudo|doas` runs it as normal user.

## E. Smoke tests (new session)

| # | Type this | Expected |
|---|---|---|
| 1 | `Add a subtract function to math.js` | Gate line: small, `brainstorming`. Test first. Commit `feat: ...`. |
| 2 | `Add login with sessions to the API` | Gate line: `security: yes -> grilling`. ADR written. At finish: differential-review and local opengrep run. |
| 3 | `Draw the architecture` | diagram-design with project profile. No Mermaid. |
| 4 | In repo with `web: false`: `check the homepage in a browser` | Agent says `web` is off and offers `agent-project-init --with web`. |
| 5 | `How do I deploy this?` | deployment-patterns, then canary-watch with URLs from `docs/DEPLOY.md`. |
| 6 | `Build me a workspace for weekly client reports` | `icm-architect` asks its step 1 questions. No gate line to brainstorming or grilling on top. Walk test at end. |
| 7 | `Compare Postgres and SQLite for this app`, then `Deploy to staging` | Simple English. Comparison table (options as rows). After deploy: one row per server: Server, Env, Version, Status, Canary. |
