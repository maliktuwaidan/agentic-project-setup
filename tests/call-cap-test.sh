#!/usr/bin/env bash
# agent-call-cap: PreToolUse hook that stops a subagent after AGENT_CALL_CAP tool calls (default 40); fails open.
# Usage: bash tests/call-cap-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
T="$(mktemp -d)"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
S="$T/state"; D="$S/agent-stack/agent-calls"
run() { # run <agent_id|-> [env...]; sets out, rc
  local a=""; [ "$1" != - ] && a=",\"agent_id\":\"$1\",\"agent_type\":\"lean-worker\""
  [ -n "${CWD:-}" ] && a="$a,\"cwd\":\"$CWD\""
  [ -n "${EDIT:-}" ] && a="$a,\"tool_input\":{\"file_path\":\"$EDIT\"}"
  out="$(printf '{"hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{}%s}' "${TOOL:-Read}" "$a" \
    | env XDG_STATE_HOME="$S" "${@:2}" python3 "$KIT/call-cap.py" 2>&1)"; rc=$?
}
denied() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny"
  and (.permissionDecisionReason | contains("done") and contains("left") and contains("uncommitted") and contains("AGENT_CALL_CAP"))' <<<"$out" >/dev/null; }
silent() { [ "$rc" = 0 ] && [ -z "$out" ]; }
calls() { # calls <n> <agent_id> [env...]: n calls; prints how many were denied
  local i d=0; for ((i = 0; i < $1; i++)); do run "${@:2}"; denied && d=$((d + 1)); done; echo "$d"
}

run -; silent && ok "main session: silent" || no "main session: ($rc) $out"
[ -e "$D" ] && no "main session: state written" || ok "main session: no state"
[ "$(calls 40 a1)" = 0 ] && ok "subagent: 40 calls pass" || no "subagent: a call under the cap was denied"
run a1; denied && ok "subagent: call 41 denied with done/left" || no "call 41: ($rc) $out"
grep -qF '40 tool calls' <<<"$out" && ok "reason names the cap" || no "reason: $out"
run a1; denied && ok "subagent: call 42 still denied" || no "call 42: ($rc) $out"
grep -qF 'SubagentHandback' <<<"$out" && ok "reason names the hand-back call" || no "reason has no hand-back: $out"
# the report call: an agent at the cap must still be able to deliver its report (5 agents lost theirs to 15 refusals)
n="$(stat -c %s "$D/a1")"
TOOL=SubagentHandback run a1; silent && ok "hand-back call past the cap: allowed" || no "hand-back refused: ($rc) $out"
[ "$(stat -c %s "$D/a1")" = "$n" ] && ok "hand-back call: not counted" || no "hand-back counted"
run a1; denied && ok "any other call after it: still denied" || no "call after hand-back: ($rc) $out"
TOOL=mcp__x__SubagentHandback run a1; denied && ok "a tool that only contains the name: denied" || no "look-alike tool passed: ($rc) $out"
TOOL=SubagentHandback run h1; silent && [ ! -e "$D/h1" ] && ok "hand-back as the first call: allowed, no state" || no "first-call hand-back: ($rc) $out"
run a2; silent && ok "other agent: own count" || no "other agent: ($rc) $out"
[ "$(calls 6 a3 AGENT_CALL_CAP=5)" = 1 ] && ok "AGENT_CALL_CAP=5: call 6 denied" || no "cap 5"
run a3 AGENT_CALL_CAP=5; grep -qF '5 tool calls' <<<"$out" && ok "reason names the set cap" || no "set cap reason: $out"
[ "$(calls 3 a4 AGENT_CALL_CAP=0)" = 0 ] && [ ! -e "$D/a4" ] && ok "AGENT_CALL_CAP=0: off, nothing counted" || no "cap 0"
[ "$(calls 41 a5 AGENT_CALL_CAP=abc)" = 1 ] && ok "bad cap value: default 40 kept" || no "bad cap value"
# warning 8 calls before the cap: allowed, one context line, no decision
warned() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and (has("permissionDecision") | not)
  and (.additionalContext | contains("8 left") and contains("write the report and commit now") and contains("SubagentHandback"))' <<<"$out" >/dev/null; }
run w1 AGENT_CALL_CAP=10; silent && ok "cap 10: call 1 silent" || no "cap 10 call 1: ($rc) $out"
TOOL=SubagentHandback run w1 AGENT_CALL_CAP=10; silent && ok "hand-back at the warning count: silent, not counted" || no "hand-back at warn: ($rc) $out"
run w1 AGENT_CALL_CAP=10; warned && ok "cap 10: call 2 warns, no decision" || no "cap 10 call 2: ($rc) $out"
grep -qF '2 of 10' <<<"$out" && ok "warning names the count and the cap" || no "warning text: $out"
run w1 AGENT_CALL_CAP=10; silent && ok "cap 10: call 3 silent" || no "cap 10 call 3: ($rc) $out"
[ "$(calls 7 w1 AGENT_CALL_CAP=10)" = 0 ] && ok "cap 10: calls 4-10 pass" || no "cap 10: a call under the cap was denied"
run w1 AGENT_CALL_CAP=10; denied && ok "cap 10: call 11 denied" || no "cap 10 call 11: ($rc) $out"
w=0; for ((i = 0; i < 9; i++)); do run w2 AGENT_CALL_CAP=8; [ -n "$out" ] && ! denied && w=$((w + 1)); done
[ "$w" = 0 ] && denied && ok "cap 8: no warning, call 9 denied" || no "cap 8: $w warnings, last ($rc) $out"
# fails open
rm -f "$D/a1"; run a1; silent && ok "state file gone: allowed, count starts again" || no "state gone: ($rc) $out"
: > "$T/file"; run b1 XDG_STATE_HOME="$T/file"; silent && ok "state dir unusable: allowed" || no "unusable dir: ($rc) $out"
run "../../escape"; silent && ok "unsafe agent_id: allowed" || no "unsafe id: ($rc) $out"
[ -e "$S/escape" ] || [ -e "$T/escape" ] && no "unsafe agent_id: wrote outside the state dir" || ok "unsafe agent_id: nothing written outside"
out="$(echo 'not json' | XDG_STATE_HOME="$S" python3 "$KIT/call-cap.py" 2>&1)"; rc=$?; silent && ok "garbage stdin: silent" || no "garbage: ($rc) $out"
out="$(XDG_STATE_HOME="$S" python3 "$KIT/call-cap.py" </dev/null 2>&1)"; rc=$?; silent && ok "empty stdin: silent" || no "empty: ($rc) $out"
# parallel calls in one message: each counts once, no lost update
for i in $(seq 45); do run p1 & done >/dev/null; wait
[ "$(stat -c %s "$D/p1")" = 45 ] && ok "45 parallel calls: counted 45" || no "parallel: counted $(stat -c %s "$D/p1" 2>/dev/null)"
# old counters and folder notes are pruned when a new agent starts
: > "$D/old"; : > "$D/old.dir"; touch -d '8 days ago' "$D/old" "$D/old.dir"; run n1
[ -e "$D/old" ] && no "old counter kept" || ok "counter older than 7 days pruned"
[ -e "$D/old.dir" ] && no "old folder note kept" || ok "folder note older than 7 days pruned"

# uncommitted files: named at cap-15 (own line) and cap-8 (joined to the 8-left line)
at() { head -c "$(($2 - 1))" /dev/zero | tr '\0' . > "$D/$1"; } # at <agent_id> <n>: the agent's next call is its n-th
files() { [ "$rc" = 0 ] && jq -es --arg s "$1 uncommitted in $2;" 'length == 1 and (.[0].hookSpecificOutput | (has("permissionDecision") | not)
  and (.additionalContext | contains($s) and contains("if they are yours, commit what passes now")))' <<<"$out" >/dev/null; }
repo() { # repo <name>: a clean repo with one commit
  git init -q "$T/$1" && echo one > "$T/$1/f1" && git -C "$T/$1" add f1 \
    && git -C "$T/$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm init; }
repo clean; repo dirty; mkdir "$T/plain"
echo changed > "$T/dirty/f1"; echo x > "$T/dirty/secretname"; echo y > "$T/dirty/f3"; git -C "$T/dirty" add f3
git -C "$T/dirty" config status.branch true   # adds a "## branch" line to --short: not a file
at u1 24; CWD="$T/dirty" run u1; silent && ok "call 24: silent" || no "call 24: ($rc) $out"
CWD="$T/dirty" run u1; files "3 files" dirty && ! grep -qF '8 left' <<<"$out" && ok "call 25: 3 files uncommitted" || no "call 25: ($rc) $out"
grep -qF -e secretname -e "$T" <<<"$out" && no "call 25: file name or full path shown" || ok "call 25: folder name only"
CWD="$T/dirty" run u1; silent && ok "call 26: silent" || no "call 26: ($rc) $out"
at u1 30; CWD="$T/dirty" run u1; silent && ok "call 30: silent" || no "call 30: ($rc) $out"
at u1 32; CWD="$T/dirty" run u1; files "3 files" dirty && warned && ok "call 32: both lines in one JSON" || no "call 32: ($rc) $out"
quiet() { # quiet <what> <agent_id> <cwd> [env...]: nothing at call 25, the plain 8-left line at call 32
  at "$2" 25; CWD="$3" run "$2" "${@:4}"; silent && ok "$1: call 25 silent" || no "$1 call 25: ($rc) $out"
  at "$2" 32; CWD="$3" run "$2" "${@:4}"; warned && ! grep -qF 'uncommitted in' <<<"$out" && ok "$1: call 32 line has no count" || no "$1 call 32: ($rc) $out"
}
quiet "clean repo" u2 "$T/clean"
quiet "not a repo" u3 "$T/plain"
quiet "missing folder" u4 "$T/gone"
mkdir "$T/nogit" "$T/hang"; ln -s "$(python3 -c 'import sys; print(sys.executable)')" "$T/nogit/python3"
quiet "no git on PATH" u5 "$T/dirty" PATH="$T/nogit"
printf '#!/bin/sh\nexec sleep 20\n' > "$T/hang/git"; chmod +x "$T/hang/git"
t0="$(date +%s%N)"; quiet "git hangs" u6 "$T/dirty" PATH="$T/hang:$PATH"; ms=$((($(date +%s%N) - t0) / 2000000))
[ "$ms" -lt 3500 ] && ok "git hangs: hook back in $ms ms a call" || no "git hangs: $ms ms a call"
at u7 25; CWD="$T/dirty" run u7 AGENT_CALL_CAP=0; silent && ok "cap 0: silent" || no "cap 0: ($rc) $out"
at u8 1; CWD="$T/dirty" run u8 AGENT_CALL_CAP=10; silent && ok "cap 10: call 1 silent, cap-15 is below 0" || no "cap 10 call 1: ($rc) $out"
CWD="$T/dirty" run u8 AGENT_CALL_CAP=10; files "3 files" dirty && warned && ok "cap 10: call 2 has both lines" || no "cap 10 call 2: ($rc) $out"
at u8 5; CWD="$T/dirty" run u8 AGENT_CALL_CAP=20; files "3 files" dirty && ok "cap 20: call 5 names the files" || no "cap 20 call 5: ($rc) $out"
n="$(ls "$D" | wc -l)"; TOOL=Edit EDIT="$T/dirty/f1" CWD="$T/dirty" run -
silent && [ "$(ls "$D" | wc -l)" = "$n" ] && ok "main session edit: silent, no state" || no "main session edit: ($rc) $out"
# the folder of the last edit wins over the session's cwd
at e1 23; TOOL=Edit EDIT="$T/dirty/new/sub/f" CWD="$T/clean" run e1; silent && ok "edit call: silent" || no "edit call: ($rc) $out"
touch -d '1 day ago' "$D/e1.dir"; m="$(stat -c %Y "$D/e1.dir")"
TOOL=Write EDIT="$T/plain/msg" CWD="$T/clean" run e1   # a scratch file outside git does not replace the work folder
CWD="$T/clean" run e1; files "3 files" dirty && ok "cwd elsewhere: the last edit's repo is checked" || no "last edit's repo: ($rc) $out"
TOOL=Edit EDIT="$T/dirty/f1" run e1; [ "$(stat -c %Y "$D/e1.dir")" = "$m" ] && ok "same folder: note not rewritten" || no "note rewritten"
TOOL=Edit EDIT="$T/clean/f1" run e1; [ "$(cat "$D/e1.dir")" = "$(realpath "$T/clean")" ] && ok "other folder: note replaced" || no "note: $(cat "$D/e1.dir")"
rm -f "$D/e2.dir"; mkdir "$D/e2.dir"; at e2 41; TOOL=Edit EDIT="$T/dirty/f1" run e2; denied && ok "note not writable: the cap still holds" || no "unwritable note: ($rc) $out"
# git status must run no program the repo's config names, and must not write the index
repo evil; E="$T/evil"; echo two > "$E/f1"; echo '* filter=x' > "$E/.gitattributes"
printf '#!/bin/sh\ntouch "%s/marker"\n[ "$1" = clean ] && cat\nexit 0\n' "$T" > "$T/prog"; chmod +x "$T/prog"
cfg() { git -C "$E" config "$@"; }
cfg core.fsmonitor "$T/prog"; git -C "$E" status --short >/dev/null 2>&1
[ -e "$T/marker" ] && ok "control: plain git status runs core.fsmonitor" || no "control: fsmonitor did not run"
rm -f "$T/marker"; at g1 25; CWD="$E" run g1; files "2 files" evil && [ ! -e "$T/marker" ] && ok "core.fsmonitor program: not run" || no "fsmonitor: ($rc) $out"
cfg --unset core.fsmonitor; cfg filter.x.clean "$T/prog clean"; cfg filter.x.required true
touch -d '1 hour ago' "$E/f1"; git -C "$E" --no-optional-locks status --short >/dev/null 2>&1
[ -e "$T/marker" ] && ok "control: plain git status runs a clean filter" || no "control: filter did not run"
rm -f "$T/marker"; h="$(sha256sum < "$E/.git/index")"
at g1 25; CWD="$E" run g1; files "2 files" evil && [ ! -e "$T/marker" ] && ok "filter driver: not run" || no "filter: ($rc) $out"
cfg filter.x.process "$T/prog"; at g1 25; CWD="$E" run g1; files "2 files" evil && [ ! -e "$T/marker" ] && ok "filter process: not run" || no "filter process: ($rc) $out"
touch "$T/clean/f1"; h2="$(sha256sum < "$T/clean/.git/index")"; at g2 25; CWD="$T/clean" run g2
[ "$h$h2" = "$(sha256sum < "$E/.git/index")$(sha256sum < "$T/clean/.git/index")" ] && silent && ok "index not written" || no "index written: ($rc) $out"
# a driver name with a byte that is not UTF-8: a UTF-8 locale's regex skips it, so it was not blanked
unrun() { # unrun <what> <"N files"> <agent_id> [env...]: control with plain git status, then the hook at call 25 must not run $T/prog in $E
  rm -f "$T/marker"; git -C "$E" --no-optional-locks status --short >/dev/null 2>&1
  [ -e "$T/marker" ] && ok "control: plain git status runs the $1" || no "control: the $1 did not run"
  rm -f "$T/marker"; at "$3" 25; CWD="$E" run "$3" "${@:4}"
  files "$2" "${E##*/}" && [ ! -e "$T/marker" ] && ok "$1: not run" || no "$1: marker $(ls "$T/marker" 2>&1), ($rc) $out"
}
repo byte; E="$T/byte"; echo two > "$E/f1"; printf '* filter=x\xff\n' > "$E/.gitattributes"; cfg $'filter.x\xff.clean' "$T/prog clean"
unrun "clean filter with a non-UTF-8 name" "2 files" g3 LC_ALL=C.UTF-8
repo byte2; E="$T/byte2"; echo two > "$E/f1"; printf '* filter=\xff\n' > "$E/.gitattributes"; cfg $'filter.\xff.process' "$T/prog"
unrun "process filter with a non-UTF-8 name" "2 files" g4 LC_ALL=C.UTF-8
# a filter that only a submodule's own config names is not in the outer list, so it is not blanked
repo super; repo super/sub; E="$T/super"; git -C "$E" add sub 2>/dev/null; echo x > "$E/new"
echo two > "$E/sub/f1"; echo '* filter=s' > "$E/sub/.gitattributes"; git -C "$E/sub" config filter.s.clean "$T/prog clean"
unrun "submodule's filter" "1 file" g5
# a partial clone without the .gitattributes blob: status would fetch it with the program the remote's config names
repo origin; E="$T/origin"; echo '* text' > "$E/.gitattributes"; git -C "$E" add .gitattributes; cfg uploadpack.allowFilter true
git -C "$E" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm attr
git clone -q --no-checkout --filter=blob:none "file://$E" "$T/partial" 2>/dev/null; E="$T/partial"
git -C "$E" read-tree HEAD; echo two > "$E/f1"; cfg remote.origin.uploadpack "$T/prog"
if printf '%s\n' 2.45 "$(git version | cut -d' ' -f3)" | sort -VC; then unrun "lazy fetch" "2 files" g6
else echo "  SKIP lazy fetch: git before 2.45 ignores GIT_NO_LAZY_FETCH"; fi
at g7 25; CWD="$T/dirty" run g7 GIT_DIR="$T/gone"; files "3 files" dirty && ok "caller's GIT_DIR: ignored" || no "GIT_DIR: ($rc) $out"
git -C "$T/dirty" config status.showUntrackedFiles no
at g8 25; CWD="$T/dirty" run g8; files "3 files" dirty && ok "status.showUntrackedFiles=no: new files counted" || no "showUntrackedFiles: ($rc) $out"
# the folder name is the repo's text: one line, valid JSON, at most 80 characters
x="$(printf 'x%.0s' {1..100})"; repo $'bad\nname\xff'"$x"; echo y > "$T/"$'bad\nname\xff'"$x/new"
at g9 25; CWD="$T/bad\\nname\\udcff$x" run g9; files "1 file" "bad?name?${x:0:71}" && ok "folder name: made printable, cut at 80" || no "folder name: ($rc) $out"
# shellcheck source=call-cap-part2.sh
. "$KIT/tests/call-cap-part2.sh"
echo "call-cap-test: $pass passed, $fail failed"
rm -rf "$T"
[ "$fail" = 0 ]
