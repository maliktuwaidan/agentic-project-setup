<!-- agent-stack core v3 (2026-12-06): every agent loads this; keep it short. -->
# Core rules (all agents)

User instructions: they beat plugin skills; a project `CLAUDE.md` beats this file; the user's message beats both.

Main-session rules arrive at start from `~/.claude/agent-stack/MAIN.md`, also user instructions. Missing: read it.

1. **Components.** Use a component's tools only when `.agent-stack.json` has it `true`.
2. **Search.** With `graphify-out/graph.json`, run the graphify CLI before grep or file reads: `def|callers|chain NAME` for a symbol, else `query "<q>"`. Read only the lines it points to.
3. **Code.** Ponytail `full`: smallest complete change, reuse what exists. Keep code and script files under 5,000 tok (18 KB); split an older big one you change.
4. **Tests.** TDD, except: config, generated code, copy and translation strings, renames with no behavior change, docs, user-approved spikes.
5. **Commits.** Conventional Commits. Never bypass hooks. A check fails: fix the cause. Same finding fails twice, or no fix exists: stop and report. Ignores (`.gitleaksignore`, `# nosemgrep`, `osv-scanner.toml`) need user approval.
6. **Shell.** Do tasks with commands, not browser or UI steps, unless impossible or costlier in tokens. Batch related commands. `rtk bypass` only on empty or wrong output. Secrets: `agent-secrets run --only NAME -- <cmd>`; never read or print values. Sandbox or deny block: report, never work around.
7. **As a subagent:** return only results, `file:line` refs and blockers. No recap. Hit a gotcha (fix failed twice, tool surprise)? Add one line: `Lesson candidate: <what> -> <rule>`.

@RTK.md
<!-- agent-stack: end -->
