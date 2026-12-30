# Tool map: Claude Code

The rule files are written for any AI. This file says what Claude Code calls each thing (part 1) and holds the steps only Claude Code needs (part 2). Another AI tool gets its own folder beside this one (`tools/<ai-tool>/TOOLS.md` in the kit, KIT-3): same terms in part 1, its own part 2. A term its tool lacks says "none: <what to do instead>".

## 1. Terms

| Term in the rules | In Claude Code |
|---|---|
| question tool, question round | `AskUserQuestion`; none in `claude -p` |
| plan mode, plan file, plan approval | plan mode; its plan file; `ExitPlanMode` |
| subagent, agent type, description | `Agent` tool, `subagent_type`, `description`; several steps in one script: `Workflow` |
| read-only search agent; general agent | `Explore`; `general-purpose` |
| turn limit of an agent | `maxTurns` in its file in `~/.claude/agents/` |
| hand-back call | `SubagentHandback` |
| shell; read, edit, write tool | `Bash`; `Read` (`offset`, `limit`), `Edit` (`old_string`, `new_string`), `Write` |
| load tool schemas on demand | `ToolSearch`, one call, `select:<name>,<name>` |
| background call, completion notice | `Bash` with `run_in_background`; the notice wakes the session |
| fresh session | `/clear`, or a new session (`start_session`, `hand_off_to_session` in the app) |
| session start; message to another session | `start_session`; `SendMessage` |
| compaction | automatic at `autoCompactWindow`, or `/compact`; keeps about the first 5,000 tokens of a loaded skill |
| goal | `/goal`, ends with `/goal clear` |
| skill loader, `/name` | `Skill` tool, or the user types `/name`; files in `~/.claude/skills/` |
| review of a PR, asked by hand | `/code-review` |
| AI tool's settings files | `~/.claude/settings.json`, `.claude/settings*.json` in a repo; `env` there holds the `AGENT_*` values |
| hook | `hooks` in `~/.claude/settings.json` (`PreToolUse`, `PostToolUse`, `UserPromptSubmit`, `SessionStart`) |
| project rules, older rules file | `CLAUDE.md`; in kit repos a link to `AGENTS.md` (never an `@AGENTS.md` import: it is skipped when the session starts in a subfolder); `.claude/rules/*.md` load by themselves |
| kit folder | `~/.claude/agent-stack/` (`~/.agents/agent-stack` is a link to it) |
| reply contract | output style `agent-stack` (`outputStyle` in the settings) |
| session list | the app's `list_sessions`, with `include_archived: true` and no `group` or `linked`, and a limit above the number of sessions (default 20): one call |
| transcripts, plans, memory, typed prompts | `~/.claude/projects/`, `~/.claude/plans/`, `~/.claude/projects/<repo>/memory/`, `~/.claude/history.jsonl` |
| headless run | `claude -p` |

## 2. Steps only Claude Code needs

Find yours: `grep -n '^- \*\*TOOL' TOOLS.md`. App = the desktop app.

- **TOOL-1** In: the error "no verdict: a hook changed this call's input" or "classifier gave no verdict" (auto mode must review a call, and the output filter `rtk` rewrote it). Do: send that command alone in its message with the filter prefix already written, once; read files with `Read`, which needs no review. Never reword it to hide what it does (CORE-8). Check: it ran. Why: 2026-12-20, 8 failed calls in 2 sessions and 3 subagents; 2026-12-23, 32 refused calls in one day, mostly `cat`, `sed -n` and `grep` chains in another worktree. That the prefixed resend passes is one data point.
- **TOOL-2** In: a goal's first turn. Do: name each done-condition only the owner can judge (their own look, a word like "intuitive", a login you lack) and ask the owner to restate it as one the session can prove (gate passed, ship done, screenshot sent). Check: every item can be proved here. Why: a goal that included the owner's own look woke one session 34 times after the work was done: 325 calls, 85.8M tokens.
- **TOOL-3** In: a goal where only an owner answer is left. Do: ask with `AskUserQuestion`: an open question keeps the turn from ending, and the goal judge runs only when a turn ends. One option's label repeats the goal's own judgment words and holds no second decision; a release go-ahead is its own question. No question tool: say once that the items need `/goal clear`, then end each later wake-up in one line. Never end that turn on a waiting line. Check: no wake-up while it is open. Why: 2026-12-20, a goal that held "intuitive" cost 171 wake-ups and 36.1M tokens while the owner was away 13.5 hours; an answer whose label joined the verdict with a release go-ahead was refused: 4 goal wakes.
- **TOOL-4** In: items outside the goal text. Do: list them as "out of goal scope, carded" (a separate task); never pull a carded task back in to satisfy the judge. Check: the goal text is unchanged. Why: about 4,100 s and 15M tokens in 2 sessions.
- **TOOL-5** In: a test that runs `claude -p`. Do: `agent-headless-check` first (exit 77 = skip: not logged in: hand the owner the one-line test). Permission probes: neutral fixture names (a name like `token.txt` makes the model refuse on its own), `--setting-sources project`, score only `permission_denials`; a hook that reads settings from disk does not see `--settings`: give it its own config dir in the hook command. Check: the skip message, or a real run. Why: a permission test failed "Not logged in" and the planned check never ran; model refusals were read as denials.
- **TOOL-6** In: publishing or republishing an artifact. Do: read its latest version in the same turn first, and say so in the brief of every agent that publishes. Check: the publish is accepted. Why: 2026-12-20, a refused publish and two parallel subagents with the same refusal: 3,260 s, about 19.5M tokens.
- **TOOL-7** In: work on a PR outside the session's own folder. Do: start the session in the checkout of that PR's repository; already elsewhere: skip `bind_pr`: `gh pr checks <n> --repo <owner>/<repo>`. Check: the checks are listed. Why: refused in 4 sessions; 2026-12-27, 2 sessions waited 382 s on its permission.
- **TOOL-8** In: `update_plan` or `wrap_up` gives one "PreToolUse hook did not respond" timeout. Do: no retry in that turn; write the closing message in the full reply shape. Check: the shape is there. Why: identical retries up to 3 times, about 400 s and 4M tokens in 6 sessions.
- **TOOL-9** In: `start_session`, `SendMessage` or a `ccd_pr` tool gives one "host client unreachable" or "PreToolUse hook did not respond" timeout. Do: `gh` and `git` for the rest of the turn; ask the owner at turn end for what only the app can do; a question for another session whose send failed goes into `wrap_up` at once. Check: no second send. Why: 4 such timeouts in 3 sessions; 2026-12-19, one child sent the same question twice, both timed out.
- **TOOL-10** In: offering a fresh session after `ExitPlanMode`, or in a turn begun by a hook, a notice or another session. Do: the app refuses a session card on the turn after the approval ("this turn's request did not come from someone at this app's composer"), so the choice goes in a question round before it (DETAIL-2.5); passed 100k only after the last round: one text line, no card. In an automated turn propose the card (`own_initiative`) and let the question say "click the card to start". Over the merge limit: offer the release session's card and let the owner approve there. Check: the owner was asked once. Why: 2026-12-19, plan approved at 195k, card refused, about 60 parent calls at 195k to 310k; 2026-12-24, 4 sessions asked the owner twice, one waited 1,114 s.
- **TOOL-11** In: a linked session (GOT-6.40). Do: a card start returns only a task id, so the detach line fires on the first app note that names it. A started session missing from the linked-sessions line is detached or deleted: tell the owner it reports to them directly. Detach is `detach_session`: it can be refused for a child that shares another session's worktree or that the owner placed; `use_worktree: true` in `start_session` gives it its own. Check: `get_session`, or its transcript's last record, before stating its status. Why: 2026-12-21, two parents relayed notes for about 12M tokens after a card start.
- **TOOL-12** In: a terminal tab shared with the owner. Do: `read_terminal` before reading its output file. Check: the prompt is back.
- **TOOL-13** In: a goal, and the owner accepted a row as open. Do: that row no longer holds the goal open: never work on it or ask again; if the goal still wakes you, ask once for `/goal clear` (TOOL-3). Check: the goal is cleared or met. Why: 2026-12-27, 22 wake-ups after the owner's word: 21 calls, 9.2M tokens.
- **TOOL-14** In: a server short of memory. Do: do not count on `stop_session` to free it: it only interrupts the running turn; wait, or end the session. Check: `free` shows the memory back.
- **TOOL-15** In: a search that must include binary files. Do: `command grep` (the shell's wrapped `grep` skips them). Check: a known match in a binary file is found.
- **TOOL-16** In: a session card (`start_session`, `own_initiative`). Do: leave out `cwd`, `host`, `environment` and `preset`: only `user_asked` takes them; a folder the new session needs goes into the brief. Check: the result holds a task id. Why: 2026-12-29, 11 refusals in 7 sessions.
- **TOOL-17** In: work that will need several sessions one after the other. Do: an auto build starts them all in one turn (TOOL-18); else tell the owner at the start that each one needs a click on its card; never ask for a standing yes to start them: the app refuses a start in a turn that a notice or another session began (TOOL-10). Check: no such promise is in the chat or the state file. Why: 2026-12-29, a coordinator asked for it, got it, had to take it back, and the owner clicked 5 times.
- **TOOL-18** In: AUTO-2.1. Do: only in a turn the owner typed in the desktop app: not the turn after `ExitPlanMode`, not from a phone or Remote Control, not after a question's answer in a turn a notice began. One `start_session` per session, `user_asked`, `use_worktree: true`, the title `<feature>: <step>`. Source and children run in the same bypass mode: a message to a bypass session from one that is not waits for the owner's approval. `agent-auto ship` runs with `run_in_background` and a `timeout` of 7200000 (the default stops it after 30 minutes, risk `data` waits an hour; stopped, it ships nothing: start it again for the same offer); it reads the transcript of the session in `CLAUDE_CODE_SESSION_ID`. Check: each call returned a session id, and the first message between two children arrived. Why: the app refuses `start_session` in every other turn (TOOL-10, TOOL-17), and draws a session below the one that started it.
