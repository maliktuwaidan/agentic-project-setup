#!/usr/bin/env bash
# Usage: tests/lesson-route-test.sh <kit dir>
# Lessons route by project: stack-sync stops when a stack entry names the project it runs in (the kit
# repo is public), --force sends anyway, a blocked run changes nothing; the skill and MAIN.md carry the rule;
# verify finds unpushed lessons/* branches (temp HOME)
set -uo pipefail
KIT="$(cd "$1" && pwd)"; T=/tmp/lesson-route-test
rm -rf /tmp/lesson-route-test; mkdir -p "$T/home/.claude/agent-stack" "$T/work"
export HOME="$T/home" CLAUDE_CONFIG_DIR="$T/home/.claude"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
INBOX="$CLAUDE_CONFIG_DIR/agent-stack/lessons-inbox.md"; HEAD_TXT='# Stack lessons inbox

<!-- entries below -->'
L="$KIT/lessons.sh"; fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
sum() { sha256sum "$INBOX" | cut -d' ' -f1; }
entry() { printf '%s\n- 2026-12-07 | gotcha | %s\n  What: %s\n  Rule: %s\n' "$HEAD_TXT" "$1" "$2" "$3" > "$INBOX"; }
branches() { git -C "$T/kit" branch --list 'lessons/*' | grep -c . || true; }

# kit clone (public repo) and a project repo with its own origin
git init -q -b main "$T/kit"; git -C "$T/kit" remote add origin https://github.com/maliktuwaidan/agentic-project-setup.git
printf '# Stack lessons inbox\n' > "$T/kit/LESSONS-INBOX.md"; git -C "$T/kit" add -A; git -C "$T/kit" commit -qm init
P="$T/work/payments-api"; git init -q -b main "$P"; git -C "$P" remote add origin git@github.com:acme/payments-api.git
sync() { sleep 1; (cd "$1" || exit; shift; bash "$L" stack-sync --repo "$T/kit" "$@" >"$T/out.log" 2>&1); }

# 1 entry names the repo folder: blocked, nothing changed
entry "bootstrap.sh" "the deploy of payments-api failed twice" "retry"; s0="$(sum)"
sync "$P"; rc=$?
[ "$rc" = 1 ] && grep -q 'name this project' "$T/out.log" && [ "$(sum)" = "$s0" ] && [ "$(branches)" = 0 ] \
  && ok "repo name in an entry: blocked, inbox and kit untouched" || { cat "$T/out.log"; no "repo name block (rc=$rc)"; }

# 2 origin slug, 3 absolute path
entry "ci" "see acme/payments-api for the job" "x"; sync "$P"; [ $? = 1 ] && ok "origin slug: blocked" || no "origin slug"
entry "ci" "file $P/src/a.ts broke" "x"; sync "$P"; [ $? = 1 ] && ok "repo path: blocked" || no "repo path"

# 4 whole word only
entry "ci" "payments-apiary is another word" "x"; sync "$P"; [ $? = 0 ] && ok "similar word is not a match" || { cat "$T/out.log"; no "whole word"; }
git -C "$T/kit" switch -q main

# 5 kit-only entry passes without force; the inbox is emptied by the sync
entry "bootstrap.sh" "pins were not re-read" "re-run install"
sync "$P"; [ $? = 0 ] && [ "$(branches)" = 2 ] && ! grep -q '^- 2026' "$INBOX" && ok "kit-only entry: synced, inbox emptied" || { cat "$T/out.log"; no "kit entry"; }
# the entry regex must reach awk intact: a mangled one warns, matches every line, ships the header and wipes it here
! grep -qi 'warning' "$T/out.log" && ok "sync prints no warnings" || { cat "$T/out.log"; no "sync warnings"; }
grep -q '^<!-- entries below -->' "$INBOX" && ok "inbox header kept" || no "inbox header wiped: $(cat "$INBOX")"
b="$(git -C "$T/kit" branch --list 'lessons/*' --sort=-committerdate --format='%(refname:short)' | head -1)"
[ "$(git -C "$T/kit" show "$b:LESSONS-INBOX.md" | grep -c '^# Stack lessons inbox')" = 1 ] && ok "only entries reach the kit inbox" || no "header copied into the kit inbox"
# a hostname can carry a project or customer name: the public branch, commit and comment use a neutral label
h="$(uname -n)"; h="${h%%.*}"
[[ $b =~ ^lessons/server-[0-9a-f]{6}- ]] && ! grep -qF "$h" <<<"$(git -C "$T/kit" log -1 --format=%B "$b")" \
  && ! grep -qF "$h" <<<"$(git -C "$T/kit" show "$b:LESSONS-INBOX.md")" && ok "neutral server label ($b)" || no "hostname in branch, commit or file ($b)"
git -C "$T/kit" switch -q main; entry "bootstrap.sh" "label check" "x"
AGENT_STACK_SERVER=lab-1 sync "$P"; grep -q . <<<"$(git -C "$T/kit" branch --list 'lessons/lab-1-*')" && ok "AGENT_STACK_SERVER sets the label" || { cat "$T/out.log"; no "AGENT_STACK_SERVER label"; }
git -C "$T/kit" switch -q main
git -C "$T/kit" branch --list 'lessons/lab-1-*' --format='%(refname:short)' | xargs -r git -C "$T/kit" branch -q -D

# 6 --force sends a blocked entry
entry "bootstrap.sh" "payments-api is only a word here" "x"
sync "$P" --force; [ $? = 0 ] && [ "$(branches)" = 3 ] && ok "--force sends anyway" || { cat "$T/out.log"; no "--force"; }
git -C "$T/kit" switch -q main

# 7 not blocked: run inside the kit itself, from a folder with no repo, from a second clone of the kit
entry "bootstrap.sh" "payments-api again" "x"; sync "$T/kit"; [ $? = 0 ] && ok "inside the kit repo: no check" || no "kit repo run"
git -C "$T/kit" switch -q main
mkdir -p "$T/nogit"; entry "bootstrap.sh" "payments-api again" "x"; sync "$T/nogit"; [ $? = 0 ] && ok "outside any repo: no check" || no "no repo run"
git -C "$T/kit" switch -q main
git init -q -b main "$T/work/kitcopy"; git -C "$T/work/kitcopy" remote add origin https://github.com/maliktuwaidan/agentic-project-setup.git
entry "bootstrap.sh" "agentic-project-setup notes" "x"; sync "$T/work/kitcopy"; [ $? = 0 ] && ok "second clone of the kit: no check" || no "kit copy run"
git -C "$T/kit" switch -q main

# 8 options
bash "$L" stack-sync --nope >/dev/null 2>&1; [ $? = 2 ] && ok "unknown option: exit 2" || no "unknown option"
grep -q -- '--force' <<<"$(bash "$L" --help)" && ok "--help lists --force" || no "--help"

# 9 the rule is in the skill and MAIN.md
grep -q 'public kit repo' "$KIT/skills/lesson/SKILL.md" && grep -q 'Never remove first' "$KIT/skills/lesson/SKILL.md" \
  && grep -q 'moved from stack inbox' "$KIT/skills/lesson/SKILL.md" && ok "lesson skill: public rule and safe move" || no "lesson skill text"
grep -q 'public repo' "$KIT/03b-MAIN.md" && ok "MAIN.md: public repo rule" || no "MAIN.md text"

# 10 verify warns about unpushed lessons/* branches (a fresh clone would lose them)
git init -q --bare -b main "$T/origin.git"; git init -q -b main "$T/kit2"
git -C "$T/kit2" remote add origin "$T/origin.git"; printf 'x\n' > "$T/kit2/f"; git -C "$T/kit2" add -A; git -C "$T/kit2" commit -qm init
git -C "$T/kit2" push -q origin main
git -C "$T/kit2" branch lessons/h-1; git -C "$T/kit2" push -q origin lessons/h-1          # pushed
git -C "$T/kit2" branch lessons/h-2                                                        # never pushed
git -C "$T/kit2" switch -q -c lessons/h-3; git -C "$T/kit2" push -q origin lessons/h-3
printf 'y\n' >> "$T/kit2/f"; git -C "$T/kit2" commit -qam more; git -C "$T/kit2" switch -q main  # pushed, then a commit after
git -C "$T/kit2" switch -q -c feature/other; git -C "$T/kit2" switch -q main                # not a lessons branch
got="$(source "$KIT/bootstrap.sh" >/dev/null 2>&1; unpushed_lessons "$T/kit2" | sort | tr '\n' ' ')"
[ "$got" = "lessons/h-2 lessons/h-3 " ] && ok "verify lists never-pushed and ahead lessons branches only" || no "unpushed list: $got"
git -C "$T/kit2" push -q origin lessons/h-2 lessons/h-3
got="$(source "$KIT/bootstrap.sh" >/dev/null 2>&1; unpushed_lessons "$T/kit2" | tr '\n' ' ')"
[ -z "$got" ] && ok "after pushing: nothing unpushed" || no "after push: $got"

[ "$fails" -eq 0 ]
