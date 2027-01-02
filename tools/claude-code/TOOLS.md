# Tool map: Claude Code

Rule files fit any AI. This file: what Claude Code calls each thing (part 1), steps only Claude Code needs (part 2). Another AI tool gets own folder beside this one (`tools/<ai-tool>/TOOLS.md` in kit, KIT-3): same terms in part 1, own part 2. Term its tool lacks: "none: <what to do instead>".

## 1. Terms

| Term in rules | In Claude Code |
|---|---|
| question tool, question round | `AskUserQuestion`; none in `claude -p` |
| plan mode, plan file, plan approval | plan mode; its plan file; `ExitPlanMode` |
| subagent, agent type, description | `Agent` tool, `subagent_type`, `description`; several steps in one script: `Workflow` |
| read-only search agent; general agent | `Explore`; `general-purpose` |
| turn limit of agent | `maxTurns` in its file in `~/.claude/agents/` |
| hand-back call | `SubagentHandback` |
| shell; read, edit, write tool | `Bash`; `Read` (`offset`, `limit`), `Edit` (`old_string`, `new_string`), `Write` |
| load tool schemas on demand | `ToolSearch`, one call, `select:<name>,<name>` |
| background call, completion notice | `Bash` with `run_in_background`; notice wakes session |
| fresh session | `/clear`, or new session (`start_session`, `hand_off_to_session` in app) |
| session start; message to another session | `start_session`; `SendMessage` |
| compaction | automatic at `autoCompactWindow`, or `/compact`; keeps about first 5,000 tokens of loaded skill |
| goal | `/goal`, ends with `/goal clear` |
| skill loader, `/name` | `Skill` tool, or user types `/name`; files in `~/.claude/skills/` |
| review of PR, asked by hand | `/code-review` |
| AI tool's settings files | `~/.claude/settings.json`, `.claude/settings*.json` in repo; `env` there holds `AGENT_*` values |
| hook | `hooks` in `~/.claude/settings.json` (`PreToolUse`, `PostToolUse`, `UserPromptSubmit`, `SessionStart`) |
| project rules, older rules file | `CLAUDE.md`; in kit repos a link to `AGENTS.md` (never an `@AGENTS.md` import: skipped when session starts in subfolder); `.claude/rules/*.md` load by themselves |
| kit folder | `~/.claude/agent-stack/` (`~/.agents/agent-stack` is link to it) |
| reply contract | output style `agent-stack` (`outputStyle` in settings) |
| session list | app's `list_sessions`, one call: `include_archived: true`, no `group` or `linked`, limit above number of sessions (default 20) |
| transcripts, plans, memory, typed prompts | `~/.claude/projects/`, `~/.claude/plans/`, `~/.claude/projects/<repo>/memory/`, `~/.claude/history.jsonl` |
| headless run | `claude -p` |

## 2. Steps only Claude Code needs

Find yours: `grep -n '^- \*\*TOOL' TOOLS.md`. App = desktop app.

- **TOOL-1** In: error "no verdict: a hook changed this call's input" or "classifier gave no verdict" (auto mode must review a call, and output filter `rtk` rewrote it). Do: send that command alone, filter prefix already written, once; read files with `Read` (needs no review). Never reword it to hide what it does (CORE-8). Check: it ran. Why: 2026-12-20, 8 failed calls in 2 sessions and 3 subagents; 2026-12-23, 32 refused calls in one day, mostly `cat`, `sed -n` and `grep` chains in another worktree. That prefixed resend passes: one data point.
- **TOOL-2** In: a goal's first turn. Do: name each done-condition only owner can judge (own look, a word like "intuitive", a login you lack), ask owner to restate it as one session can prove (gate passed, ship done, screenshot sent). Check: every item can be proved here. Why: a goal with owner's own look woke one session 34 times after work was done: 325 calls, 85.8M tokens.
- **TOOL-3** In: a goal where only owner answer is left. Do: ask with `AskUserQuestion`: open question keeps turn from ending, and goal judge runs only at turn end. One option's label repeats goal's own judgment words, holds no second decision; release go-ahead is its own question. No question tool: say once that items need `/goal clear`, then end each later wake-up in one line. Never end that turn on waiting line. Check: no wake-up while it is open. Why: 2026-12-20, a goal that held "intuitive" cost 171 wake-ups, 36.1M tokens while owner was away 13.5 hours; answer whose label joined verdict with release go-ahead was refused: 4 goal wakes.
- **TOOL-4** In: items outside goal text. Do: list as "out of goal scope, carded" (separate task); never pull a carded task back in to satisfy judge. Check: goal text is unchanged. Why: about 4,100 s and 15M tokens in 2 sessions.
- **TOOL-5** In: a test that runs `claude -p`. Do: `agent-headless-check` first (exit 77 = skip, not logged in: hand owner one-line test). Permission probes: neutral fixture names (a name like `token.txt` makes model refuse on its own), `--setting-sources project`, score only `permission_denials`; hook that reads settings from disk does not see `--settings`: give it own config dir in hook command. Check: skip message, or real run. Why: a permission test failed "Not logged in", planned check never ran; model refusals were read as denials.
- **TOOL-6** In: publishing or republishing an artifact. Do: read its latest version in same turn first, and say so in brief of every agent that publishes. Check: publish is accepted. Why: 2026-12-20, a refused publish and two parallel subagents with same refusal: 3,260 s, about 19.5M tokens.
- **TOOL-7** In: work on PR outside session's own folder. Do: start session in checkout of that PR's repository; already elsewhere: skip `bind_pr`: `gh pr checks <n> --repo <owner>/<repo>`. Check: checks are listed. Why: refused in 4 sessions; 2026-12-27, 2 sessions waited 382 s on its permission.
- **TOOL-8** In: `update_plan` or `wrap_up` gives one "PreToolUse hook did not respond" timeout. Do: no retry in that turn; write closing message in full reply shape. Check: shape is there. Why: up to 3 identical retries, about 400 s and 4M tokens in 6 sessions.
- **TOOL-9** In: `start_session`, `SendMessage` or a `ccd_pr` tool gives one "host client unreachable" or "PreToolUse hook did not respond" timeout. Do: `gh` and `git` for rest of turn; at turn end ask owner for what only app can do; question for another session whose send failed goes into `wrap_up` at once. Check: no second send. Why: 4 such timeouts in 3 sessions; 2026-12-19, one child sent same question twice, both timed out.
- **TOOL-10** In: offering a fresh session after `ExitPlanMode`, or in a turn begun by hook, notice or another session. Do: app refuses a session card on turn after approval ("this turn's request did not come from someone at this app's composer"), so choice goes in question round before it (DETAIL-2.5); passed 100k only after last round: one text line, no card. Automated turn: propose card (`own_initiative`), question says "click the card to start". Over merge limit: offer release session's card, owner approves there. Check: owner was asked once. Why: 2026-12-19, plan approved at 195k, card refused, about 60 parent calls at 195k to 310k; 2026-12-24, 4 sessions asked owner twice, one waited 1,114 s.
- **TOOL-11** In: a linked session (GOT-6.40). Do: a card start returns only task id, so detach line fires on first app note that names it. Started session missing from linked-sessions line is detached or deleted: tell owner it reports to them directly. Detach is `detach_session`: can be refused for child that shares another session's worktree or that owner placed; `use_worktree: true` in `start_session` gives it its own. Check: `get_session`, or its transcript's last record, before stating its status. Why: 2026-12-21, two parents relayed notes for about 12M tokens after card start.
- **TOOL-12** In: a terminal tab shared with owner. Do: `read_terminal` before reading its output file. Check: prompt is back.
- **TOOL-13** In: a goal, and owner accepted a row as open. Do: that row no longer holds goal open: never work on it or ask again; goal still wakes you: ask once for `/goal clear` (TOOL-3). Check: goal is cleared or met. Why: 2026-12-27, 22 wake-ups after owner's word: 21 calls, 9.2M tokens.
- **TOOL-14** In: a server short of memory. Do: `stop_session` does not free it, only interrupts running turn: wait, or end session. Check: `free` shows memory back.
- **TOOL-15** In: a search that must include binary files. Do: `command grep` (shell's wrapped `grep` skips them). Check: a known match in binary file is found.
- **TOOL-16** In: a session card (`start_session`, `own_initiative`). Do: leave out `cwd`, `host`, `environment`, `preset`: only `user_asked` takes them; folder new session needs goes into brief. Check: result holds task id. Why: 2026-12-29, 11 refusals in 7 sessions.
- **TOOL-17** In: work that will need several sessions one after the other. Do: auto build starts them all in one turn (TOOL-18); else tell owner at start each one needs a click on its card; never ask for standing yes to start them: app refuses a start in a turn that notice or another session began (TOOL-10). Check: no such promise in chat or state file. Why: 2026-12-29, a coordinator asked for it, got it, had to take it back, owner clicked 5 times.
- **TOOL-18** In: AUTO-2.1. Do: only in a turn owner typed in desktop app: not turn after `ExitPlanMode`, not from phone or Remote Control, not after question's answer in a turn a notice began. One `start_session` per session, `user_asked`, `use_worktree: true`, title `<feature>: <step>`. Source and children run in same bypass mode: message to bypass session from one that is not waits for owner's approval. `agent-auto ship` runs with `run_in_background` and a `timeout` of 7200000 (default stops it after 30 minutes, risk `data` waits an hour; stopped, it ships nothing: start it again for same offer); it reads transcript of session in `CLAUDE_CODE_SESSION_ID`. Check: each call returned a session id, first message between two children arrived. Why: app refuses `start_session` in every other turn (TOOL-10, TOOL-17), and lists a session below the one that started it.
