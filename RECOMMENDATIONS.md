# Recommendations: config and owner tasks

What to choose, and what to do, so a server and its repos stay safe and working. Details are in the docs each row names (`02-install.md`, `04-verify.md`, `UPGRADE.md`). Since decision 31 there is no Bash sandbox: every Bash command runs with no prompt, and the agent can read every key and token on the server. The choices below keep the damage small if a key is seen.

## 1. Recommended server config

| Setting | Recommended | Why | How |
|---|---|---|---|
| Install | `--install-prereqs` on a new server | installs base packages, pinned gh and Node, `ssh-agent` | `curl -fsSL https://raw.githubusercontent.com/maliktuwaidan/agentic-project-setup/main/install.sh \| sh -s -- --install-prereqs`, then `claude` once to log in |
| Install with no terminal (cloud-init, CI) | Pass every answer as a flag | no question waits; an unanswered question counts as "off" for that run | `GH_TOKEN=... sh -s -- --install-prereqs --private-repos --no-gh-git` |
| Private repos, other forges, private deps | `--private-repos` only where needed | installs the pinned `forge` CLI; servers without it stay smaller | `~/agent-stack/install.sh --private-repos` (`--no-private-repos` turns it off) |
| git over HTTPS with the gh login | `--no-gh-git` (default) | a per-repo deploy key reaches one repo; the gh login reaches every repo your account can see | turn on (`--gh-git`) only on a server that works only on your own GitHub repos |
| Auto-update | On for dev servers; off for servers that can deploy to production | whatever merges to the kit's `main` runs there within a day | `--auto-update` / `--no-auto-update` (kept) |
| Weekly token report | On for servers where agents do real work | it finds the costly steps (agents over 40 calls, long contexts, repeated hand runs) and adds numbers-only cost lessons to the stack inbox; no model call | `--token-report` / `--no-token-report` (kept); `agent-token-usage --project <repo>` any time |
| Failure reports | On (default) | the summary is redacted and has no logs; it helps fix install bugs | `--no-report` only if even redacted distro and tool names must stay private |
| Stack lessons | Keep the kit deploy key (default) | lets the server send lessons back to the kit by PR | `--no-push-key` on client servers that must not push anywhere |
| Permission mode | `bypassPermissions` (kit default, decision 68); not for root | no permission prompts; Read and Edit deny rules and the kit's hooks still apply, but no safety check looks at a call | nothing to do; `~/agent-stack/install.sh --no-bypass` (kept) for `auto` on a server that must keep the check. Protect the main branch on the forge where a merge ships a live site |
| Reply shape | output style `agent-stack` (kit default when unset, decision 60) | sent with every request, in every folder | leave `outputStyle` unset; do not pick another style with `/output-style` in a repo (it saves to that repo and turns the shape off there) |
| Auto-compact window | `800000` (kit default when unset, decision 53) | the last backstop, at about 767k tokens on a 1M model; the 200k reminder and the 600k block still ask for a fresh session first, because each call reads the whole context again | leave it, or set `autoCompactWindow` in `~/.claude/settings.json` (a lower number costs less) |
| Context reminder and block | 200k and 600k (kit defaults, decision 53) | the reminder asks for a fresh session; the block stops one prompt, and one more after each compaction: send it again to go on | `AGENT_CONTEXT_NUDGE` and `AGENT_CONTEXT_BLOCK` in `~/.claude/settings.json` `env` (`200000` or `200k`, 0 = off, each on its own; lower numbers cost less); `AGENT_GOAL_NUDGE` 0 = no line on a `/goal` prompt |
| Context gate | 250k (kit default, decisions 59 and 64) | refuses new agents, workflows, `agent-forge pr land` and edits (hand-off notes, plans, memory, lesson and temp files pass) in the main session: hand off to a fresh session | `AGENT_CONTEXT_GATE` in `~/.claude/settings.json` `env` (0 = off) |
| Plan approval gate | 100k (kit default) | refuses a plan approval once per session when no question offered a fresh session | `AGENT_CONTEXT_PLAN` in `~/.claude/settings.json` `env` (0 = off) |
| Auto build (decision 71) | Off (default); on per repo after `04-verify.md` C39 passed on that server | builds and ships a feature after one approval; nobody looks at each call, and it ships to production without a word, at risk `normal` with no wait | in `.agent-stack.json` on the default branch: `"auto": {"build": true, "ship": true}`; `"windows": {"normal": 300, "high": 900, "data": 1800}` changes the waits (this one gives `normal` 5 minutes; default 0, 900, 1800). Before `ship`: `agent-repo-access setup` in that repo (`agent-forge pr list` answers), a tested rollback, a backup you restored once and live checks in `docs/DEPLOY.md` |
| Secrets store | Default (fnox, age, always unlocked) | unattended runs keep working | back up the store key and the store ([three folders](02-install.md#back-up-and-restore-the-store)) offline, again after each new or changed secret |
| Chromium for web e2e and Playwright MCP | On (default, required since decision 42) | the web pre-push and Playwright MCP need it; install and verify fail without it | first install with `--install-prereqs` (needs root for its libraries); `--no-chromium` only on a server with no web repos (`--chromium` back on, kept) |
| Parallel subagents and the CPU gate | On (default: 60% of total CPU for agents and commands; memory over 70% and under 1536 MB available for new agents only, decisions 49 and 54) | independent steps finish sooner, and a full server gets nothing new: agents and commands wait in a queue and are sent again until they start, never dropped (decision 51); on low memory alone a new agent is refused at once (decision 54); a new conversation is told the server is busy | leave `AGENT_CPU_MAX` and `AGENT_MEM_MAX` unset; on a server where other services always use more, raise them in `~/.claude/settings.json` `env`, else every command waits |
| Shared MCP servers | On where sessions start with server-level MCP servers (a `.mcp.json` in the home folder), decision 55 | every session starts its own copy of each one: 8 sessions with 5 servers were 40 processes and 2.75 GB on one server | `agent-mcp-share import <file>`, then new sessions; `agent-mcp-share status`. Not for browser or per-repo servers |
| `/retro` scope | Every session you still see, in every repo (default, decision 47) | a session past a limit is never checked, and never cleaned up | leave `AGENT_RETRO_SESSIONS` and `AGENT_RETRO_DAYS` unset; a first pass that costs too much: set them in `~/.claude/settings.json` `env` (for example `"AGENT_RETRO_SESSIONS": "10"`), or say "retro 10" for one run |
| Claude Code | 2.1.285 or newer | tested minimum | `claude update` |

## 2. Owner tasks after upgrading to decision 31 to 33

| Rank | Severity | Mandatory | Why | Action |
|---|---|---|---|---|
| 1 | High | Yes | The server still runs the old kit: sandbox settings, plain kit deploy key | `~/agent-stack/install.sh` in your own terminal, not from a Claude session started before the update (its old sandbox blocks the install); auto-update servers: by the next day. Then start a new Claude session |
| 2 | High | Yes | Without the store key, every stored secret and SSH key is lost | Copy the store key and the store ([three folders](02-install.md#back-up-and-restore-the-store)) to offline storage |
| 3 | High | Yes | The update moves `~/.ssh/agent-stack-kit` into the store; the push must still work | `agent-lessons check-push` shows "push to kit repo OK" |
| 4 | High | Yes, if a repo is private or off GitHub | Agents cannot push or merge there until it is set up | `~/agent-stack/install.sh --private-repos`, then in each such repo `agent-repo-access setup` (section 3) |
| 5 | Medium | Yes | First real run on a non-GitHub forge | One private repo end to end: `04-verify.md` C22 |
| 6 | Medium | No | Answer the new install questions with a terminal once, so unattended runs know your choice | `~/agent-stack/install.sh` in a terminal; answer private repos and gh-git |
| 7 | Low | No | Old packages no longer used | Remove bubblewrap, socat and the bwrap AppArmor profile if nothing else needs them |

## 3. Per-repo checklist

| Rank | Severity | Mandatory | Why | Action |
|---|---|---|---|---|
| 1 | High | Yes | Turns on only the parts this repo needs | `agent-project-init --dry-run`, then `agent-project-init`; commit the files |
| 2 | High | Yes, for private repos and non-GitHub forges | Push auth, PR token and merge policy | `agent-repo-access setup` in your terminal; add the deploy key it prints (write access), or paste a one-time admin token |
| 3 | High | Yes | `agent-forge pr merge` waits for checks; the forge must require them too | On the forge: protect `main` (PR required, required status checks, no force push) |
| 4 | High | Yes | Pick who merges | `.agent-stack.json` `.merge.policy`: `auto` for your own repos (the agent merges green PRs without asking, decision 72); `ask` when a merge to `main` deploys to production; `none` for push only. `.merge.method`: `squash` |
| 5 | Medium | Yes, if it has private dependencies | Tools that run git need a read token per host | `agent-repo-access deps`; use read-only tokens, scoped to the repos the dependencies live in |
| 6 | Medium | Yes, if a command needs a secret | Values stay out of the repo and the transcript | `agent-secrets set NAME`, then `agent-secrets allow NAME '<exact command>'` (no globs); CI names in `.agent-stack.json` `.secrets.ci`, then `agent-secrets ci-check` |
| 7 | Medium | Yes | Proves fetch, push and token work | `agent-repo-access check` |
| 8 | Low | No | Owner files the kit leaves for you | Fill CODEOWNERS (for your forge) and the contact in `SECURITY.md` |

Choose the narrowest push auth that works:

| Forge | Recommended push auth | Token for PRs and merges |
|---|---|---|
| github.com | SSH deploy key (`--access ssh`); `gh` login only for your own repos | none if `gh` can see the repo, else a fine-grained token (`GH_TOKEN`) |
| GitLab, Forgejo, Gitea, GitHub Enterprise | SSH deploy key with write access | project or repo access token (`FORGE_TOKEN`) |
| Bitbucket Cloud | HTTPS repo access token (its repo keys are read-only) | the same token |
| Gerrit, other hosts | SSH deploy key | none: push only, or `.merge.command` |

## 4. Periodic maintenance

| Rank | Severity | Mandatory | Why | Action |
|---|---|---|---|---|
| 1 | High | Yes | A stored secret seen in a transcript or shell history must be replaced | When verify shows `secret seen: NAME`: rotate it at the source, then `agent-secrets set NAME` (SSH: `agent-secrets ssh-new NAME --replace` and swap the key on the forge) |
| 2 | High | Yes | Verify warnings show broken access early | Weekly, or after each update: read the `WARN` lines of `~/agent-stack/bootstrap.sh --verify` (auto-update logs: `agent-stack-update --status`) |
| 3 | Medium | Yes | A new or rebuilt server needs its own store key backup | After `agent-secrets init` on any server: back up the store key and the store ([three folders](02-install.md#back-up-and-restore-the-store)) offline |
| 4 | Medium | Yes | Old keys on forges are open doors | Every 3 months, and when a server is removed: delete unused deploy keys (`agent-stack <host>`) on each forge; `agent-repo-access remove` and `agent-secrets rm` on the server |
| 5 | Medium | No | Allowed commands grow over time | Every 3 months: `agent-secrets list`; `agent-secrets revoke` what is no longer needed |
| 6 | Medium | No | Tokens have no expiry in the kit (owner choice) | Set an expiry on the forge side where it offers one, and rotate before it ends ([which command for which token](02-install.md#rotate-a-secret-or-the-store-key)) |
| 7 | Medium | No | Rules alone drift; cost lessons need numbers | Weekly (or with `--token-report`): `agent-token-usage`, then `/retro` in the repos it names; after a cost rule is promoted, check the next report shows the drop |
| 8 | Medium | No | Hiccups repeat until a rule or trigger stops them | After a hard session, or when `agent-lessons status` shows a `hiccups` count: `/retro` (audits every session you still see, in every repo, flagged first); use Desktop and archive sessions: start it from the Desktop app; monthly: `agent-hiccups triggers`, and fix NOISY or DEAD triggers |
| 9 | Low | Yes, for maintainers | Pins drift from upstream | Monthly: `UPGRADE.md` part 2 (releases at least 3 days old); watch the Monday CI run |
| 10 | Low | No | Repos change | After big changes to a repo: `agent-project-init` again (it only adds what is missing); once after decision 31, with `--drop-old-sandbox` |
