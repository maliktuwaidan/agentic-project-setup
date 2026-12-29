# shellcheck shell=bash disable=SC2015,SC2016,SC2154
# Part 2 of call-cap-test.sh (sourced: its run, at, calls, denied, silent, ok, no): the two calls that still pass after the cap.
sh_call() { # sh_call <agent_id> <command> [env...]: one shell call; sets out, rc
  out="$(jq -cn --arg a "$1" --arg c "$2" '{hook_event_name: "PreToolUse", tool_name: "Bash", agent_id: $a, tool_input: {command: $c}}' \
    | env XDG_STATE_HOME="$S" "${@:3}" python3 "$KIT/call-cap.py" 2>&1)"; rc=$?
}
open() { denied && jq -e --argjson w "$1" --argjson c "$2" '.hookSpecificOutput.permissionDecisionReason
  | (contains("one file write") == $w) and (contains("one commit") == $c)' <<<"$out" >/dev/null; } # open <write?> <commit?>: refused, names what is open

at r1 41; run r1; open true true && ok "past the cap: refused, both passes named" || no "both open: ($rc) $out"
TOOL=Write EDIT="$T/plain/report.md" run r1; silent && ok "report write past the cap: passes" || no "report write: ($rc) $out"
TOOL=Write EDIT="$T/plain/report.md" run r1; open false true && ok "second write: refused, only the commit is open" || no "second write: ($rc) $out"
sh_call r1 'git commit -F m'; silent && ok "commit past the cap: passes" || no "commit: ($rc) $out"
sh_call r1 'git commit -F m'; open false false && ok "second commit: refused, nothing is open" || no "second commit: ($rc) $out"
at r2 41; sh_call r2 'git commit -F m'; silent && run r2 && open true false && ok "commit first: only the write is open" || no "commit first: ($rc) $out"
TOOL=Edit EDIT="$T/plain/report.md" run r2; denied && ok "edit tool past the cap: refused" || no "edit: ($rc) $out"

# the write pass is for a report file only: .md or .txt, as given and as resolved, never in a .git folder
W="$T/w"; mkdir -p "$W/x/.git/hooks" "$W/src" "$W/a/b"
ln -s "$W/x/.git/config" "$W/link.md"; ln -s "$W/x/.git/new.md" "$W/new.md"; ln -s "$W/x/.git" "$W/gitdir"
ln -s "$W/src/app.py" "$W/code.md"; ln -s "$W/a/b" "$W/deep"
at w 41
for f in x/.git/config .git/hooks/pre-commit src/app.py notes.MD.sh link.md new.md gitdir/a.md code.md x/.git/a.md x/.GIT/a.md \
  src/../x/.git/a.txt deep/../link.md report report.md/ .md/run ''; do
  TOOL=Write EDIT="$W/$f" run w; open true true && ok "write refused: $f" || no "write passed or no reason: $f: ($rc) $out"
done
TOOL=Write EDIT=link.md CWD="$W" run w; open true true && ok "write refused: a relative link into .git" || no "relative link: ($rc) $out"
TOOL=Write run w; open true true && ok "write refused: no path" || no "write without a path: ($rc) $out"
jq -e '.hookSpecificOutput.permissionDecisionReason | contains(".md or .txt")' <<<"$out" >/dev/null && ok "the refusal names .md or .txt" || no "refusal text: $out"
TOOL=Write EDIT="$W/report.md" run w; silent && ok "none of the refused writes used the pass" || no "write pass was used up: ($rc) $out"
TOOL=Write EDIT="$W/report.md" run w; open false true && ok "report.md again: refused" || no "second report.md: ($rc) $out"
at w2 41; TOOL=Write EDIT=Report.TXT CWD="$W" run w2; silent && ok "write passes: Report.TXT, relative" || no "Report.TXT: ($rc) $out"
sh_call r3 'git commit -F m'; at r3 41; sh_call r3 'git commit -F m'; silent && ok "a commit under the cap does not use the pass" || no "early commit used it: ($rc) $out"
at r4 41; for i in $(seq 8); do (sh_call r4 'git commit -F m'; silent && echo x) & done > "$T/won"; wait
[ "$(wc -l < "$T/won")" = 1 ] && ok "8 parallel commits: one passes" || no "parallel commits passed: $(wc -l < "$T/won")"

i=0
while IFS= read -r c; do
  i=$((i + 1)); at "s$i" 41; sh_call "s$i" "$c"; silent && ok "passes: $c" || no "commit refused: $c: $out"
done <<'EOF'
cd /a/b && git add a.py 'b c.py' && git commit -F /tmp/m && git log -1 --format='%ae %ce'
cd "/a b"; git add -A; git commit -m 'fix: x; y && z | $(n)'
GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL="a@b.c" GIT_COMMITTER_NAME='a b' GIT_COMMITTER_EMAIL=a@b.c git commit -m "fix(x): y" -- a
git commit -qam x&&git log -1 --oneline --stat
git commit -q -F m
git add -A && git commit -F m && git log -1 --oneline
git commit --quiet --all --signoff --file=m -- a --amend
git commit -a -s "--message=fix: x"
git commit -m --amend
git add -A && git commit -F m
git add -u && git commit -F m
git add . && git commit -F m
git add -- a 'b c.py' && git commit -F m
git add a.py dir/b.md && git commit -F m
git add --all --update --force --verbose --intent-to-add -f -v -N a && git commit -F m
git add -- -p && git commit -F m
EOF
sh_call_nl=$'git commit -m \'fix: x\n\nbody\''; at nl 41; sh_call nl "$sh_call_nl"; silent && ok "passes: a message of several lines" || no "several lines: $out"

at q 41
while IFS= read -r c; do
  sh_call q "$c"; open true true && ok "refused: $c" || no "passed or no reason: $c: ($rc) $out"
done <<'EOF'
git commit -F m && rm -rf x
git commit -m "$(cat f)"
git commit -m "`cat f`"
git commit -m $(cat f)
git commit -m "$X"
git push
git commit -F m && git push
git commit -F m; git push origin x
echo x > f; git commit -F m
git commit -F m > f
git commit -F m 2>&1
git commit -F - < f
git commit -F - <<< x
git commit -F <(rm x)
git commit -F m | tee f
git commit -F m || rm x
git commit -F m & rm x
git commit -F m &
git commit -m 'a' 'b
git commit -m "a\"; rm x; \""
git commit -m a\ b
git add a && cd /x && git commit -F m
cd /x
cd /x && rm y && git commit -F m
cd /x y=1 git commit -F m
git add a
git log -1
git add a && git log -1
git commit -F m && git log -2
git commit -F m && git log
git commit -F m && git log -1 --output=f
git commit -F m && git log -1 "--output=f"
git commit -F m && git log -1 --outp''ut f
git commit -F m && git log -1 -p --ext-diff
git -c core.hooksPath=/x commit -F m
git -C /x commit -F m
git commit-tree x
GIT_EDITOR='rm x' git commit
PATH=/x git commit -F m
GIT_AUTHOR_NAME=a rm x
GIT_AUTHOR_NAME=a
(git commit -F m)
{ git commit -F m; }
! git commit -F m
git commit -F m;; rm x
git commit -F m # x
bash -c 'git commit -F m'
rm x; git commit -F m
git commit --amend -F m
git commit --no-verify -F m
git commit -n -F m
git commit -qnF m
git commit -e -F m
git commit --edit -F m
git commit -F m --amend
git commit -F m "--am"'end'
git commit -m"'" --amend
git commit -c HEAD
git commit -C HEAD
git commit --fixup HEAD
git commit --fixup=HEAD -m x
git commit --interactive -m x
git commit -p -m x
git commit -S -m x
git commit --trailer=a:b -m x
git commit --messag=x
git commit -m x a.py
git commit -m
git commit
git commit -qa
git commit -- a
git add -e a && git commit -F m
git add -p && git commit -F m
git add -i && git commit -F m
git add --edit a && git commit -F m
git add --pathspec-from-file=f && git commit -F m
git add a -p && git commit -F m
git add -Ap && git commit -F m
git add '-'"e" a && git commit -F m
git add --inter && git commit -F m
EOF
sh_call q $'git commit -F m\nrm x'; denied && ok "refused: a second line" || no "second line: ($rc) $out"
sh_call q $'git commit -F m\n'; denied && ok "refused: a line end after the commit" || no "line end: ($rc) $out"
sh_call q "git commit -m $(printf 'x%.0s' {1..9000})"; denied && ok "refused: longer than 8000 characters" || no "long: ($rc) $out"
sh_call q ''; denied && ok "refused: empty command" || no "empty command: ($rc) $out"
sh_call q 'git commit -F m'; silent && ok "none of the refused calls used the pass" || no "pass was used up: ($rc) $out"

# judging that fails refuses the call: input of the wrong type, a pass that cannot be recorded
for v in '"x"' '{"command":7}' '{"command":["git commit"]}' null; do
  at z1 41; out="$(printf '{"tool_name":"Bash","agent_id":"z1","tool_input":%s}' "$v" | XDG_STATE_HOME="$S" python3 "$KIT/call-cap.py" 2>&1)"; rc=$?
  denied && ok "refused: tool_input $v" || no "tool_input $v: ($rc) $out"
done
at z2 41; chmod 500 "$D"; sh_call z2 'git commit -F m'; chmod 700 "$D"
[ "$(id -u)" = 0 ] && echo "  SKIP unwritable state folder: root" || { denied && ok "pass cannot be recorded: refused" || no "unrecorded pass: ($rc) $out"; }
sh_call q 'git push' AGENT_CALL_CAP=0; silent && ok "cap 0: past the cap, all calls pass" || no "cap 0 past the cap: ($rc) $out"
c="git add f1"; for i in $(seq 199); do c="$c && git add f$i"; done
at t1 41; sh_call t1 "$c && git commit -F m"; silent && ok "201 segments: passes" || no "201 segments: ($rc) $out"
