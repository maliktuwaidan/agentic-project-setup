# agent-stack kit: rules for changing this repo

For any AI (or person) that changes the kit. The rules the kit installs are `03*.md`, `output-styles/`, `agents/`, `skills/` and `project-template/`. Step = ID, `In` (when), `Do`, `Check` (proof). Name the IDs you followed and skipped in the PR text.

## 1. Instructions (mandatory)

- **KIT-1** In: any instruction text in the kit. Do: write it so any AI can follow it: say what to do, not which product's button does it. No AI vendor, model or product name, no tool name, slash command, config path or setting that only one AI tool has. Check: `bash tests/neutral-rules-test.sh "$PWD"`.
- **KIT-2** In: a rule or procedure. Do: break it into steps, one action each, as `- **ID** In: <when, and what is needed first>. Do: <action>. Check: <proof that can be seen>.` The ID is the file's prefix and a number; `Why:` with its numbers comes last or in `why.md`. Check: the same test (format, unique IDs, no pointer to an ID that is missing).
- **KIT-3** In: something only one AI tool has. Do: a neutral term in the rule, and its name in part 1 of `tools/<ai-tool>/TOOLS.md`; a step only that tool needs goes in part 2. Another AI tool: copy the folder, fill in its own names. Check: the term is in every `TOOLS.md`.
- **KIT-4** In: a step changes or goes. Do: keep the ID while the meaning stays; a new meaning gets the next free number; a removed ID is never used again. Check: `git grep <ID>` finds no stale pointer.
- **KIT-5** In: a refused call or an open check while you work. Do: CORE-8 (change the call to an allowed form) and CORE-9 (never skip a check or assume its result). Check: the PR text lists each check with its result, or "not checked" and why.

Not covered: hook scripts, installers, tests and the numbered human docs. They are the adapter for the AI tool the kit installs today and may name it.

## 2. Changing the kit

- **KIT-10** In: a change. Do: branch from `main`, Conventional Commits, one PR to `main`, squash merge only after the owner's word. Check: `gate` is green.
- **KIT-11** In: before the push. Do: `sh -n`, `bash -n`, `shellcheck -S warning -x`, `sh project-template/scripts/check-file-size.sh`, `bash tests/doc-numbers.sh`, and each `tests/*-test.sh "$PWD"` that covers the change (`secrets-test.sh` and `repo-access-test.sh` also need the folder of the `fnox` program: `"$PWD" "$(dirname "$(command -v fnox)")"`). A linter that CI runs and this machine lacks: run the version CI pins (the lint job names it and its checksum), or write in the PR text that lint is unproven and read that job first. Check: every result was read.
- **KIT-12** In: a new decision, check or overlap row. Do: read the last row number in that table first. Check: `tests/doc-numbers.sh`.
- **KIT-13** In: this repo is public. Do: no secrets, personal data, server, project or customer names, also not in the commit identity (`agent-lessons identity`). Check: read your own diff, and `git log --format='%ae %ce' origin/main..`.
- **KIT-14** In: a rule file near its token budget (`token-audit.py`). Do: move the reason or detail to an on-demand file, never drop the rule. Check: `bash tests/token-audit-test.sh "$PWD"`.
