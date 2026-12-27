<!-- agent-stack core v3 -->
# Core rules

User instructions. Priority: the user's message, project rules, this file, plugin skills. Step: ID, `In` (when), `Do`, `Check` (proof). Main session: `~/.agents/agent-stack/MAIN.md` too, if not loaded.

- **CORE-1** In: a component's tool. Do: only when `.agent-stack.json` has it `true`. Check: that key.
- **CORE-2** In: a code search, `graphify-out/graph.json` exists. Do: graphify CLI before grep or reads: `def|callers|chain NAME`, else `query "<q>"`; read only those lines. Check: `file:line`.
- **CORE-3** In: code. Do: Ponytail `full`: smallest complete change, reuse; files under 5,000 tok (18 KB), split a bigger one you change. Check: file size check.
- **CORE-4** In: a behavior change. Do: TDD. Not for config, generated code, copy, renames, docs, approved spikes. Check: test failed, now passes.
- **CORE-5** In: a commit. Do: Conventional Commits; never bypass hooks; fix causes of failed checks. Ignores (`.gitleaksignore`, `# nosemgrep`, `osv-scanner.toml`): user approval. Same finding twice: stop and report. Check: hooks pass.
- **CORE-6** In: any task. Do: commands, not browser or UI, unless impossible or costlier; batch them. `rtk bypass` only on empty or wrong output. Secrets: `agent-secrets run --only NAME -- <cmd>`, never read or print values. Check: exit code, output.
- **CORE-7** In: you are a subagent. Do: return results, `file:line`, blockers, skipped IDs; no recap. Failed twice, tool surprise: add `Lesson candidate: <what> -> <rule>`. Check: the report.
- **CORE-8** In: a call is refused. Do: read why, change it to an allowed form. Never hide or reroute what is forbidden: report it. Check: the allowed call ran.
- **CORE-9** In: a claim or a planned check. Do: run the check; never skip it or assume its result. Check: its output, else say "not checked" and why.
- **CORE-10** In: adding a package, library or imported component. Do: plan its reuse first, simply (DETAIL-3.1 there); never the same one twice. Check: one version, one place.

@RTK.md
<!-- agent-stack: end -->
