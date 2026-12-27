# icm-architect with the agent-stack (main session)

Read before running `icm-architect` (MAIN-2.8).

- **ICM-1** In: `icm-architect` starts. Do: its step 1 is the interview, and its approval (migration map or walk test) is the one approval; no brainstorming or grilling. Check: one interview, one approval.
- **ICM-2** In: a repo with `.agent-stack.json`. Do: the root `AGENTS.md` stays the entry (an older repo: its own rules file); the workspace gets `<workspace>/AGENTS.md` plus one routing row in the entry. Check: the entry has that row and is not replaced by a pointer.
- **ICM-3** In: `GLOSSARY.md` or an ADR is needed there. Do: link it, never copy. Check: no second copy.
- **ICM-4** In: files are moved. Do: never move `.agent-stack.json`, `lefthook.yml`, `.github/`, `docs/adr/`, `docs/lessons/`. Check: `git status` shows none of them.
