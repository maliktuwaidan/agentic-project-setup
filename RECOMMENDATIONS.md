# Recommendations: config and owner tasks

What to choose and do so server and repos stay safe and working. Details: docs each row names (`02-install.md`, `04-verify.md`, `UPGRADE.md`). No Bash sandbox since decision 31: every Bash command runs with no prompt, agent can read every key and token on server. Choices below keep damage small if a key is seen.

## 1. Recommended server config

| Setting | Recommended | Why | How |
|---|---|---|---|
| Install | `--install-prereqs` on new server | installs base packages, pinned gh and Node, `ssh-agent` | `curl -fsSL https://raw.githubusercontent.com/maliktuwaidan/agentic-project-setup/main/install.sh \| sh -s -- --install-prereqs`, then `claude` once to log in |
| Install with no terminal (cloud-init, CI) | Pass every answer as flag | no question waits; unanswered = "off" for that run | `GH_TOKEN=... sh -s -- --install-prereqs --private-repos --no-gh-git` |
| Private repos, other forges, private deps | `--private-repos` only where needed | installs pinned `forge` CLI; other servers stay smaller | `~/agent-stack/install.sh --private-repos` (`--no-private-repos` turns it off) |
| git over HTTPS with gh login | `--no-gh-git` (default) | per-repo deploy key reaches one repo; gh login reaches every repo your account can see | `--gh-git` only on server that works only on your own GitHub repos |
| Auto-update | On for dev servers; off where server can deploy to production | whatever merges to kit's `main` runs there within a day | `--auto-update` / `--no-auto-update` (kept) |
| Weekly token report | On where agents do real work | finds costly steps (agents over 40 calls, long contexts, repeated hand runs), adds numbers-only cost lessons to stack inbox; no model call | `--token-report` / `--no-token-report` (kept); `agent-token-usage --project <repo>` any time |
| Failure reports | On (default) | redacted summary, no logs; helps fix install bugs | `--no-report` only if even redacted distro and tool names must stay private |
| Stack lessons | Keep kit deploy key (default) | server sends lessons back to kit by PR | `--no-push-key` on client servers that must not push anywhere |
| Permission mode | `bypassPermissions` (kit default, decision 68); not for root | no permission prompts; Read and Edit deny rules and kit's hooks still apply, but no safety check looks at call | nothing; `~/agent-stack/install.sh --no-bypass` (kept) for `auto` on server that must keep check. Protect main branch on forge where merge ships a live site |
| Reply shape | output style `agent-stack` (kit default when unset, decision 60) | sent with every request, in every folder | leave `outputStyle` unset; do not pick another with `/output-style` in repo (saves to that repo, turns shape off there) |
| Auto-compact window | `800000` (kit default when unset, decision 53) | last backstop, about 767k tokens on 1M model; 300k reminder and 700k block still ask for fresh session first: each call reads whole context again | leave it, or set `autoCompactWindow` in `~/.claude/settings.json` (lower costs less) |
| Context reminder and block | 300k and 700k (kit defaults, decision 76) | reminder asks for fresh session; block stops one prompt, one more after each compaction: send it again to go on | `AGENT_CONTEXT_NUDGE` and `AGENT_CONTEXT_BLOCK` in `~/.claude/settings.json` `env` (`300000` or `300k`, 0 = off, each on its own; lower costs less); `AGENT_GOAL_NUDGE` 0 = no line on a `/goal` prompt |
| Context gate | 350k (kit default, decisions 59, 64 and 76) | main session: refuses new agents, workflows, `agent-forge pr land` and edits (hand-off notes, plans, memory, lesson and temp files pass): hand off to fresh session | `AGENT_CONTEXT_GATE` in `~/.claude/settings.json` `env` (0 = off) |
| Plan approval gate | 300k (kit default, decision 76) | refuses plan approval once per session when no question offered a fresh session | `AGENT_CONTEXT_PLAN` in `~/.claude/settings.json` `env` (0 = off) |
| Auto build (decision 71) | Off (default); on per repo after `04-verify.md` C39 passed on that server | builds and ships a feature after one approval; nobody looks at each call, ships to production without a word, at risk `normal` with no wait | `.agent-stack.json` on default branch: `"auto": {"build": true, "ship": true}`; `"windows": {"normal": 300, "high": 900, "data": 1800}` changes waits (here `normal` 5 minutes; default 0, 900, 1800). Before `ship`: `agent-repo-access setup` in repo (`agent-forge pr list` answers), tested rollback, a backup you restored once, live checks in `docs/DEPLOY.md` |
| Secrets store | Default (fnox, age, always unlocked) | unattended runs keep working | back up store key and store ([three folders](02-install.md#back-up-and-restore-the-store)) offline, again after each new or changed secret |
| Chromium for web e2e and Playwright MCP | On (default, required since decision 42) | web pre-push and Playwright MCP need it; install and verify fail without it | first install with `--install-prereqs` (root for its libraries); `--no-chromium` only on server with no web repos (`--chromium` back on, kept) |
| Parallel subagents and CPU gate | On (default: 60% of total CPU for agents and commands; memory over 70% and under 1536 MB available for new agents only, decisions 49 and 54) | independent steps finish sooner; full server gets nothing new: agents and commands wait in queue, sent again until they start, never dropped (decision 51); low memory alone: new agent refused at once (decision 54); new conversation is told server is busy | leave `AGENT_CPU_MAX` and `AGENT_MEM_MAX` unset; other services always use more: raise them in `~/.claude/settings.json` `env`, else every command waits |
| Shared MCP servers | On where sessions start with server-level MCP servers (`.mcp.json` in home folder), decision 55 | every session starts its own copy: 8 sessions with 5 servers were 40 processes and 2.75 GB on one server | `agent-mcp-share import <file>`, then new sessions; `agent-mcp-share status`. Not for browser or per-repo servers |
| `/retro` scope | Every session you still see, in every repo (default, decision 47) | session past a limit is never checked or cleaned up | leave `AGENT_RETRO_SESSIONS` and `AGENT_RETRO_DAYS` unset; first pass too costly: set them in `~/.claude/settings.json` `env` (e.g. `"AGENT_RETRO_SESSIONS": "10"`), or say "retro 10" for one run |
| Claude Code | 2.1.285 or newer | tested minimum | `claude update` |

## 2. Owner tasks after upgrading to decision 31 to 33

| Rank | Severity | Mandatory | Why | Action |
|---|---|---|---|---|
| 1 | High | Yes | Server still runs old kit: sandbox settings, plain kit deploy key | `~/agent-stack/install.sh` in your own terminal, not from Claude session started before update (old sandbox blocks install); auto-update servers: by next day. Then start new Claude session |
| 2 | High | Yes | Without store key, every stored secret and SSH key is lost | Copy store key and store ([three folders](02-install.md#back-up-and-restore-the-store)) to offline storage |
| 3 | High | Yes | Update moves `~/.ssh/agent-stack-kit` into store; push must still work | `agent-lessons check-push` shows "push to kit repo OK" |
| 4 | High | Yes, if repo is private or off GitHub | Agents cannot push or merge there until it is set up | `~/agent-stack/install.sh --private-repos`, then in each such repo `agent-repo-access setup` (section 3) |
| 5 | Medium | Yes | First real run on non-GitHub forge | One private repo end to end: `04-verify.md` C22 |
| 6 | Medium | No | Unattended runs then know your choice | `~/agent-stack/install.sh` in terminal once; answer private repos and gh-git |
| 7 | Low | No | Old packages no longer used | Remove bubblewrap, socat and bwrap AppArmor profile if nothing else needs them |

## 3. Per-repo checklist

| Rank | Severity | Mandatory | Why | Action |
|---|---|---|---|---|
| 1 | High | Yes | Turns on only parts this repo needs | `agent-project-init --dry-run`, then `agent-project-init`; commit files |
| 2 | High | Yes, for private repos and non-GitHub forges | Push auth, PR token, merge policy | `agent-repo-access setup` in your terminal; add deploy key it prints (write access), or paste one-time admin token |
| 3 | High | Yes | `agent-forge pr merge` waits for checks; forge must require them too | On forge: protect `main` (PR required, required status checks, no force push) |
| 4 | High | Yes | Pick who merges | `.agent-stack.json` `.merge.policy`: `auto` for your own repos (agent merges green PRs without asking, decision 72); `ask` when merge to `main` deploys to production; `none` for push only. `.merge.method`: `squash` |
| 5 | Medium | Yes, if it has private dependencies | Tools that run git need read token per host | `agent-repo-access deps`; read-only tokens, scoped to repos dependencies live in |
| 6 | Medium | Yes, if command needs secret | Values stay out of repo and transcript | `agent-secrets set NAME`, then `agent-secrets allow NAME '<exact command>'` (no globs); CI names in `.agent-stack.json` `.secrets.ci`, then `agent-secrets ci-check` |
| 7 | Medium | Yes | Proves fetch, push and token work | `agent-repo-access check` |
| 8 | Low | No | Owner files kit leaves for you | Fill CODEOWNERS (for your forge) and contact in `SECURITY.md` |

Choose narrowest push auth that works:

| Forge | Recommended push auth | Token for PRs and merges |
|---|---|---|
| github.com | SSH deploy key (`--access ssh`); `gh` login only for your own repos | none if `gh` can see repo, else a fine-grained token (`GH_TOKEN`) |
| GitLab, Forgejo, Gitea, GitHub Enterprise | SSH deploy key with write access | project or repo access token (`FORGE_TOKEN`) |
| Bitbucket Cloud | HTTPS repo access token (its repo keys are read-only) | same token |
| Gerrit, other hosts | SSH deploy key | none: push only, or `.merge.command` |

## 4. Periodic maintenance

| Rank | Severity | Mandatory | Why | Action |
|---|---|---|---|---|
| 1 | High | Yes | Stored secret seen in transcript or shell history must be replaced | Verify shows `secret seen: NAME`: rotate at source, then `agent-secrets set NAME` (SSH: `agent-secrets ssh-new NAME --replace`, swap key on forge) |
| 2 | High | Yes | Verify warnings show broken access early | Weekly, or after each update: read `WARN` lines of `~/agent-stack/bootstrap.sh --verify` (auto-update logs: `agent-stack-update --status`) |
| 3 | Medium | Yes | New or rebuilt server needs its own store key backup | After `agent-secrets init` on any server: back up store key and store ([three folders](02-install.md#back-up-and-restore-the-store)) offline |
| 4 | Medium | Yes | Old keys on forges are open doors | Every 3 months, and when server is removed: delete unused deploy keys (`agent-stack <host>`) on each forge; on server `agent-repo-access remove` and `agent-secrets rm` |
| 5 | Medium | No | Allowed commands grow over time | Every 3 months: `agent-secrets list`; `agent-secrets revoke` what is no longer needed |
| 6 | Medium | No | Tokens have no expiry in kit (owner choice) | Set expiry on forge side where it offers one, and rotate before it ends ([which command for which token](02-install.md#rotate-a-secret-or-the-store-key)) |
| 7 | Medium | No | Rules alone drift; cost lessons need numbers | Weekly (or with `--token-report`): `agent-token-usage`, then `/retro` in repos it names; cost rule promoted: check next report shows drop |
| 8 | Medium | No | Hiccups repeat until rule or trigger stops them | After hard session, or when `agent-lessons status` shows a `hiccups` count: `/retro` (audits every session you still see, every repo, flagged first); you use Desktop and archive sessions: start it from Desktop app; monthly: `agent-hiccups triggers`, fix NOISY or DEAD triggers |
| 9 | Low | Yes, for maintainers | Pins drift from upstream | Monthly: `UPGRADE.md` part 2 (releases at least 3 days old); watch Monday CI run |
| 10 | Low | No | Repos change | After big changes to repo: `agent-project-init` again (it only adds what is missing); once after decision 31, with `--drop-old-sandbox` |
