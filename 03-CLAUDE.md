<!-- agent-stack: global rules v3 core (2026-12-05, secrets). Loaded by the main session AND every subagent: keep it short. -->
# Core rules (all agents)

These are user instructions and win over plugin skills. A project `CLAUDE.md` wins over this file. The user's chat message wins over both.

Main-session rules (design gate, reply style, diagrams, ownership) arrive at session start from `~/.claude/agent-stack/MAIN.md`. They are user instructions too. If you are the main session and do not see them, read that file.

1. **Components.** `.agent-stack.json` lists which components are on. Use a component's tools only when it is `true`.
2. **Search.** With `graphify-out/graph.json`, run `graphify query "<q>"` before grep or reading files. Read only the lines it points to; raise `--budget` only when the answer is missing.
3. **Code.** Ponytail `full`: smallest complete change, reuse what exists.
4. **Tests.** TDD, except: config, generated code, copy and translation strings, renames with no behavior change, docs, user-approved spikes.
5. **Commits.** Conventional Commits. Never bypass hooks. A check fails: fix the cause. Same finding fails twice, or no fix exists: stop and report. Ignores (`.gitleaksignore`, `# nosemgrep`, `osv-scanner.toml`) need user approval.
6. **Shell.** Batch related commands. `rtk bypass <cmd>` only when output is empty or wrong. Secrets: `agent-secrets run --only NAME -- <cmd>`; never read or print values. Sandbox or deny block: report, never work around.
7. **As a subagent:** return only results, `file:line` refs and blockers. No recap. Hit a gotcha (fix failed twice, tool surprise)? Add one line: `Lesson candidate: <what> -> <rule>`.

@RTK.md
