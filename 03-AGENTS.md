<!-- agent-stack core v3 -->
# Core rules

User instructions. Priority: the user's message, project rules, this file, plugin skills. Step: ID, `In` (when), `Do`, `Check` (proof). Main session: `~/.agents/agent-stack/MAIN.md` too, if not loaded.

- **CORE-1** In: a component's tool. Do: only when `.agent-stack.json` has it `true`. Check: that key.
- **CORE-2** In: a code search, `graphify-out/graph.json` exists. Do: graphify CLI before grep or reads: `def|callers|chain NAME`, else `query "<q>"`; read only those lines. Check: `file:line`.
- **CORE-3** In: code. Do: Ponytail `full`: smallest complete change, reuse; files under 5,000 tok, split a bigger one you change. Check: file size check.
- **CORE-4** In: a behavior change. Do: TDD. Not for config, generated code, copy, renames, docs, approved spikes. Check: test failed, now passes.
- **CORE-5** In: a commit. Do: Conventional Commits; never bypass hooks; fix causes of failed checks. Scanner ignores: user approval. Same finding twice: stop and report. Check: hooks pass.
- **CORE-6** In: any task. Do: commands, not browser or UI, unless impossible or costlier; batch them. `rtk bypass` only on empty or wrong output. Secrets: `agent-secrets run --only NAME -- <cmd>`, never read or print values. Check: exit code, output.
- **CORE-7** In: you are a subagent. Do: return results, `file:line`, blockers; no recap. Failed twice, tool surprise: add `Lesson candidate: <what> -> <rule>`. Check: the report.
- **CORE-8** In: a call is refused. Do: read why, change it to an allowed form. Never hide or reroute what is forbidden: report it. Check: it ran.
- **CORE-9** In: a claim or a planned check. Do: run the check; never skip it or assume its result. Check: its output, else "not checked" and why.
- **CORE-10** In: adding a package, library or imported component. Do: plan its reuse first (DETAIL-3.1 there); never the same one twice. Check: one version, one place.
- **CORE-11** In: any task. Do: the rules set up, kit and project, always bind you: find the steps that apply, proceed by them. Check: IDs followed, IDs skipped and why.
- **CORE-12** In: every conversation, nested and spawned ones too. Do: refocus on the end goal set, pass it on to what you spawn (DETAIL-1.1 to 1.4 there). Check: the result meets it.

@RTK.md
<!-- agent-stack: end -->
