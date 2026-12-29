#!/usr/bin/env bash
# Usage: tests/neutral-rules-test.sh <kit dir>
# The kit's rule texts work for any AI and every step can be traced (decision 65; AGENTS.md KIT-1 to KIT-3).
# Runs on Markdown-only pull requests too. Then the checker itself: each kind of mistake, put in a copy, must be found.
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
check() { python3 "$KIT/tests/neutral_rules.py" "$1" 2>&1; }
if out="$(check "$KIT")"; then ok "$out"; else no "rule texts:"; echo "$out"; fi

fresh() { rm -rf "$T/kit"; mkdir -p "$T/kit"; (cd "$KIT" && tar -cf - AGENTS.md 03*.md output-styles agents skills tools project-template lib) | tar -xf - -C "$T/kit"; }
finds() { # finds <what> <text the checker must print>: the copy was changed by the caller
  local got; if got="$(check "$T/kit")"; then no "$1: not found"
  elif [[ "$got" == *"$2"* ]]; then ok "finds $1"; else no "$1: other output: $got"; fi
}
add() { printf '%s\n' "$2" >> "$T/kit/$1"; }
fresh; [ "$(check "$T/kit")" = "$out" ] && ok "a plain copy gives the same result" || no "copy: $(check "$T/kit")"
fresh; add 03b-MAIN.md "Ask Claude to do it."; finds "an AI product name" "vendor or product name: Claude"
fresh; add 03b-MAIN.md 'Use `AskUserQuestion`.'; finds "a tool name of one AI tool" "only one AI tool has: AskUserQuestion"
fresh; add skills/lesson/SKILL.md 'Read `~/.claude/x.md`.'; finds "a config path of one AI tool" "only one AI tool has: ~/.claude"
fresh; add 03d-DETAIL.md 'Run `/clear` first.'; finds "a slash command of one AI tool" "only one AI tool has: /clear"
fresh; add 03b-MAIN.md '- Always be careful.'; finds "a rule with no step ID" "a list line that is no step"
fresh; add 03b-MAIN.md '- **MAIN-9.9** In: x. Do: y.'; finds "a step with no Check" "MAIN-9.9 lacks In:, Do: or Check:"
fresh; add 03b-MAIN.md '- **MAIN-2.2** In: x. Do: y. Check: z.'; finds "an ID used twice" "MAIN-2.2 is also at"
fresh; add 03b-MAIN.md '- **TOK-9.9** In: x. Do: y. Check: z.'; finds "a prefix in the wrong file" "prefix TOK belongs to"
fresh; add 03b-MAIN.md 'See TOK-99.1.'; finds "a pointer to a missing step" "points to TOK-99.1, which no file has"
fresh; sed -i 's/^- \*\*FORGE-2\*\* In: /- **FORGE-2** /' "$T/kit/lib/access-setup.sh"; finds "a broken step in a generated rule file" "FORGE-2 lacks"
fresh; mkdir "$T/kit/tools/other"; grep -v '^| goal ' "$T/kit/tools/claude-code/TOOLS.md" | sed '/^## 2/,$d' > "$T/kit/tools/other/TOOLS.md"
finds "a tool map with a missing term" "tools/other/TOOLS.md lacks the term: goal"

# what the texts must keep saying: a refused call is changed to an allowed form, a check is never skipped or assumed
grep -q 'CORE-8.*refused.*change it to an allowed form.*Never hide or reroute' "$KIT/03-AGENTS.md" && ok "CORE-8: refused calls" || no "CORE-8 text"
grep -q 'CORE-9.*never skip it or assume its result' "$KIT/03-AGENTS.md" && ok "CORE-9: always validate" || no "CORE-9 text"
grep -q 'CORE-10.*plan its reuse first.*never the same one twice' "$KIT/03-AGENTS.md" && ok "CORE-10: reuse before install" || no "CORE-10 text"
grep -q 'CORE-11.*always bind you.*proceed by them' "$KIT/03-AGENTS.md" && ok "CORE-11: bound by the rules" || no "CORE-11 text"
grep -q 'CORE-12.*nested and spawned ones too.*refocus on the end goal.*pass it on' "$KIT/03-AGENTS.md" && ok "CORE-12: end goal" || no "CORE-12 text"
grep -q 'DETAIL-1.3.*`Goal: .*`Part: ' "$KIT/03d-DETAIL.md" && grep -q 'TOK-2.9.*`Goal:` and `Part:`.*DETAIL-1.3' "$KIT/skills/token-cost/SKILL.md" && ok "briefs carry the end goal" || no "Goal: line in briefs"
grep -q 'REPLY-8.*`Steps:`' "$KIT/output-styles/agent-stack.md" && ok "REPLY-8: the footer names the steps" || no "REPLY-8 text"
rm -rf "$T"
echo "fails=$fails"; [ "$fails" -eq 0 ]
