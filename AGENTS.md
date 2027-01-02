# agent-stack kit: rules for changing this repo

For any AI (or person) that changes kit. Rules kit installs are `03*.md`, `output-styles/`, `agents/`, `skills/` and `project-template/`. Step = ID, `In` (when), `Do`, `Check` (proof). Name IDs you followed and skipped in PR text.

## 1. Instructions (mandatory)

- **KIT-1** In: any instruction text in kit. Do: write it so any AI can follow it: say what to do, not which product's button does it. No AI vendor, model or product name, no tool name, slash command, config path or setting that only one AI tool has. Check: `bash tests/neutral-rules-test.sh "$PWD"`.
- **KIT-2** In: a rule or procedure. Do: break it into steps, one action each, as `- **ID** In: <when, and what is needed first>. Do: <action>. Check: <proof that can be seen>.` ID is file's prefix and number; `Why:` with its numbers comes last or in `why.md`. Check: same test (format, unique IDs, no pointer to ID that is missing).
- **KIT-3** In: something only one AI tool has. Do: a neutral term in rule, and its name in part 1 of `tools/<ai-tool>/TOOLS.md`; a step only that tool needs goes in part 2. Another AI tool: copy folder, fill in its own names. Check: term is in every `TOOLS.md`.
- **KIT-4** In: a step changes or goes. Do: keep ID while meaning stays; a new meaning gets next free number; a removed ID is never used again. Check: `git grep <ID>` finds no stale pointer.
- **KIT-5** In: a refused call or open check while you work. Do: CORE-8 (change call to allowed form), CORE-9 (never skip a check or assume its result). Check: PR text lists each check with its result, or "not checked" and why.
- **KIT-6** In: writing or changing any `.md` file of kit, human docs too. Do: always concise: no articles, filler or repeats, even if grammar suffers; intention stays clear. Never drop a condition, limit, number, command, ID or reason. Quoted lines and reply examples stay as they are. Check: in the diff each old fact is still there and has one reading.

KIT-1 to KIT-4 do not cover hook scripts, installers, tests and numbered human docs: adapter for the AI tool kit installs today, may name it.

## 2. Changing the kit

- **KIT-10** In: a change. Do: branch from `main`, Conventional Commits, one PR to `main`, squash merge only after owner's word. Check: `gate` is green.
- **KIT-11** In: before push. Do: `sh -n`, `bash -n`, `shellcheck -S warning -x`, `sh project-template/scripts/check-file-size.sh`, `bash tests/doc-numbers.sh`, and each `tests/*-test.sh "$PWD"` that covers change (`secrets-test.sh` and `repo-access-test.sh` also need folder of `fnox` program: `"$PWD" "$(dirname "$(command -v fnox)")"`). Linter that CI runs and this machine lacks: run version CI pins (lint job names it and its checksum), or write in PR text that lint is unproven and read that job first. Check: every result was read.
- **KIT-12** In: a new decision, check or overlap row. Do: read last row number in that table first. Check: `tests/doc-numbers.sh`.
- **KIT-13** In: this repo is public. Do: no secrets, personal data, server, project or customer names, also not in commit identity (`agent-lessons identity`). Check: read your own diff, and `git log --format='%ae %ce' origin/main..`.
- **KIT-14** In: a rule file near its token budget (`token-audit.py`). Do: create a new on-demand file that extends it, with one pointer line (ID, when to read) in the old file; never drop the rule. Add new file to the installer's list and to `FILES` in `tests/neutral_rules.py`. Check: `bash tests/token-audit-test.sh "$PWD"`, `bash tests/neutral-rules-test.sh "$PWD"`.
