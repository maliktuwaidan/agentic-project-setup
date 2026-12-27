#!/usr/bin/env bash
# agent-rtk-hook: rtk's rewrite hook, but in auto mode a compound command stays as written; anything wrong: exit 0, no output.
# Usage: bash tests/rtk-hook-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
PY="$(command -v python3)"; mkdir -p "$T/bin" "$T/home/.local/bin"
fake() { printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod 755 "$1"; }
REWRITE='[ "$*" = "hook claude" ] || exit 9; cat > "$SEEN"; echo REWRITTEN'
fake "$T/bin/rtk" "$REWRITE"
hook() { # hook: stdin is $T/in; sets out (stdout and stderr), rc
  rm -f "$T/seen"
  out="$(env HOME="$T/home" PATH="$T/bin:/usr/bin:/bin" SEEN="$T/seen" "$PY" "$KIT/rtk-hook.py" < "$T/in" 2>&1)"; rc=$?
}
run() { # run <mode, - for none> <command>
  jq -nc --arg m "$1" --arg c "$2" '{tool_name:"Bash",tool_input:{command:$c}} + (if $m == "-" then {} else {permission_mode:$m} end)' > "$T/in"; hook
}
silent() { [ "$rc" = 0 ] && [ -z "$out" ]; }
rewritten() { [ "$rc" = 0 ] && [ "$out" = REWRITTEN ] && cmp -s "$T/in" "$T/seen"; }

echo "auto mode, compound or unsure: unchanged"
while IFS= read -r c; do
  run auto "$(printf '%b' "$c")"; silent && ok "$c" || no "$c: ($rc) $out"
done <<'E'
git status && git log
git status || true
git status; git log
git status;git log
git log | head
git log |& head
git status\ngit log
git status \\\n  --short
sleep 9 &
sleep 9 & git status
git log 2>&1 | head
git log >&2 & git status
git log \\>& git status
git log $(cat f)
git log "$(cat f; cat g)"
git log `cat f`
git log "`cat f`"
diff <(git log) f
git log >(cat)
(git status)
cat <<X\na\nX
cat <<< a
git log "a" && git log "b"
git log 'a' ; git log 'b'
git log \\"a && git log \\"b
git log "a\\"" && git log "b"
git log 'a\\' && git log 'b'
git log $'a\\'' && git log 'b'
git log # it's\ngit status # it's
git log "unclosed
git log 'unclosed
git log \\
git log "${a:-"x;y"}"
git log ${a:-b}
git log >| f
E

echo "auto mode, simple: rewritten"
while IFS= read -r c; do
  run auto "$(printf '%b' "$c")"; rewritten && ok "$c" || no "$c: ($rc) $out"
done <<'E'
git status
git commit -m "a && b"
git commit -m 'a | b; c & d'
git commit -m "a\n\nb"
git commit -m "say \\"a && b\\""
git log a\\;b
git log --format=%h#%s HEAD~1
git log "$BRANCH" ${N} $1 $?
git log 2>&1
git log > f 2>&1
git log >&2
git log &> f
FOO=1 git status < f
E
run auto $'  git status\n'; rewritten && ok "blank edges are not a second command" || no "blank edges: ($rc) $out"

echo "other modes: always rewritten"
for m in default acceptEdits bypassPermissions plan -; do
  run "$m" 'git status && git log | head'; rewritten && ok "mode $m" || no "mode $m: ($rc) $out"
done

echo "anything wrong: exit 0, no output"
while IFS= read -r c; do
  printf '%s' "$c" > "$T/in"; hook; silent && ok "input: $c" || no "input: $c: ($rc) $out"
done <<'E'

not json
[1]
"x"
null
{"permission_mode":"auto"}
{"permission_mode":"auto","tool_input":null}
{"permission_mode":"auto","tool_input":{"command":["git","status"]}}
{"tool_input":{"command":null}}
E
printf '\377\376{' > "$T/in"; hook; silent && ok "input: not UTF-8" || no "not UTF-8: ($rc) $out"
run default "git log $(head -c 100000 /dev/zero | tr '\0' x)"; rewritten && ok "a long command" || no "long command: ($rc)"
jq -nc '{permission_mode:"auto",tool_input:{command:("git log " + ("\"a\" " * 50000) + "&& x")}}' > "$T/in"
rm -f "$T/seen"; out="$(timeout 5 env HOME="$T/home" PATH="$T/bin:/usr/bin:/bin" SEEN="$T/seen" "$PY" "$KIT/rtk-hook.py" < "$T/in" 2>&1)"; rc=$?
silent && ok "a long compound command is checked fast" || no "long compound: ($rc) ${out:0:200}"
fake "$T/bin/rtk" 'cat >/dev/null; echo junk; echo why >&2; exit 2'
run default 'git status'; silent && ok "rtk fails (exit 2 would block): unchanged" || no "rtk fails: ($rc) $out"
fake "$T/bin/rtk" 'exit 0'
run default "git log $(head -c 100000 /dev/zero | tr '\0' x)"; silent && ok "rtk reads no input: unchanged" || no "rtk reads nothing: ($rc) $out"
rm "$T/bin/rtk"
if env PATH=/usr/bin:/bin sh -c 'command -v rtk' >/dev/null; then echo "  SKIP rtk missing: a system rtk is installed"
else run default 'git status'; silent && ok "rtk missing: unchanged" || no "rtk missing: ($rc) $out"; fi
fake "$T/home/.local/bin/rtk" "$REWRITE"
run default 'git status'; rewritten && ok "rtk not on PATH: the kit's own copy" || no "kit copy: ($rc) $out"

echo "rtk-hook: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
