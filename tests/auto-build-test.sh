#!/usr/bin/env bash
# agent-auto: steps, limits, reviewer rule and the ship window, with a real git remote, a stub agent-forge and synthetic transcripts.
# Usage: bash tests/auto-build-test.sh <kit dir>
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "${1:?kit dir}" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_STATE_HOME="$T/state" CLAUDE_CONFIG_DIR="$T/cfg" GIT_CONFIG_GLOBAL="$T/gitconfig" PATH="$T/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
unset AGENT_SESSION_ID CLAUDE_CODE_SESSION_ID
P="$T/cfg/projects/p"; mkdir -p "$HOME" "$T/bin" "$P" "$T/cfg/projects/q"
git config --global user.name t; git config --global user.email t@example.com; git config --global init.defaultBranch main
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
A() { [ -z "$1" ] || [ -e "$P/$1.jsonl" ] || [ -n "${NOFILE:-}" ] || : > "$P/$1.jsonl"; out="$(CLAUDE_CODE_SESSION_ID="$1" python3 "$KIT/auto.py" "${@:2}" 2>&1)"; rc=$?; }   # A <session> <args...>
want() { [ "$rc" = "$1" ] && grep -qE -- "$2" <<<"$out" && ok "$3" || no "$3: ($rc) $out"; }   # want <exit code> <pattern> <name>
# checks: exit code in $STUB/checks; $STUB/say is written into the ship session while they run. head: the remote branch, or $STUB/head
cat > "$T/bin/agent-forge" <<'EOS'
#!/bin/sh
echo "$* head=${AGENT_FORGE_HEAD:-} wait=${AGENT_FORGE_LAND_TIMEOUT:-}" >> "$STUB/calls"
[ "$1" != remote ] || { cat "$STUB/remote" 2>/dev/null || echo origin; exit 0; }
case "$2" in
  checks) [ ! -e "$STUB/say" ] || { cat "$STUB/say" >> "$STUB/cfg/projects/p/shipper.jsonl"; rm "$STUB/say"; }; exit "$(cat "$STUB/checks")" ;;
  head) if [ -e "$STUB/head" ]; then cat "$STUB/head"; else printf '{"branch":"feat","sha":"%s","base":"main","state":"%s","fork":false}\n' "$(git --git-dir="$STUB/r.git" rev-parse feat)" "$(cat "$STUB/prstate" 2>/dev/null || echo open)"; fi ;;
  land) [ ! -e "$STUB/merges" ] || echo merged > "$STUB/prstate"; exit "$(cat "$STUB/land")" ;;
esac
EOS
chmod +x "$T/bin/agent-forge"; export STUB="$T"; echo 0 > "$T/checks"; echo 0 > "$T/land"; : > "$T/calls"
now() { date -u +%Y-%m-%dT%H:%M:%S.%3NZ; }
says() { jq -nc --arg t "$(now)" --arg x "$1" '{type:"assistant",timestamp:$t,message:{content:[{type:"text",text:$x}]}}'; }
types() { jq -nc --arg t "$(now)" --arg x "$1" '{type:"user",timestamp:$t,origin:{kind:"human"},message:{content:$x}}'; }
rec() { jq -nc --arg t "$(now)" "{timestamp:\$t} + $1"; }   # rec <jq object>
landed() { grep -q '^pr land' "$T/calls"; }

# ---------- a repo with a remote; auto ship on, windows of 2, 4 and 6 s ----------
git init -q --bare "$T/r.git"; git init -q "$T/w"; cd "$T/w" || exit 1
git remote add origin "$T/r.git"
ON='"windows":{"normal":2,"high":4,"data":6}'
cfg() { git switch -q main 2>/dev/null; printf '%s\n' "$1" > .agent-stack.json; git add -A; git commit -qm cfg; git push -q origin main; git switch -q feat 2>/dev/null; true; }
cfg '{"auto":{"ship":true,'"$ON"'}}'
git switch -qc feat; echo a > a; git add a; git commit -qm a; git push -q origin feat
SHA="$(git rev-parse HEAD)"

# ---------- steps ----------
A source init shop --plan docs/plan.md --sessions 9 db api:db ui:db; want 0 'can start: db$' "init: only the step that waits for nothing can start"
A source init shop --plan x --sessions 1 db; want 1 'exists' "init twice refused"
A source init loop --plan x --sessions 1 a:b b:a; want 1 'not named before' "a loop of steps refused"
A source init ../x --plan x --sessions 1 a; want 1 'lower case' "a feature name is no path"
A "" claim shop db; want 1 'no session id' "no session id: refused"
A s1 claim shop db; want 1 'join first' "a session that has not joined takes no step"
A s1 join shop; want 0 '2 of 9 sessions joined' "join"; A s1 join shop; want 0 '2 of 9' "joined twice counts once"
for x in s2 s3 s4 rev shipper; do A "$x" join shop; done
A s1 claim shop api; want 1 'waits for: db' "a step waits for the one before it"
A s1 claim shop db; want 0 'yours' "claim"
A s2 claim shop db; want 1 'runs in session s1' "one owner per step"
A s2 "done" shop db x; want 1 'not running in this session' "only the owner of a step closes it"
A s1 "done" shop db "schema in"; want 0 'can start: api, ui' "done: both next steps can start"
git worktree add -q "$T/wt" -b other; (cd "$T/wt" && CLAUDE_CODE_SESSION_ID=s2 python3 "$KIT/auto.py" claim shop ui >/dev/null 2>&1); : > "$P/s2.jsonl"; A s1 status shop
want 0 'ui: running, session s2' "a worktree shares the state"
A s3 claim shop ui --take s9; want 1 'runs in session s2' "--take names the session it takes from"
A s3 claim shop ui --take s2; want 0 'yours' "a spare takes over"
A s4 claim shop ui --take s2; want 1 'runs in session s3' "a second spare does not take it too"
A s3 park shop ui "which currency?"; want 0 'can start: api$' "a parked question leaves the other steps running"
for i in 1 2 3; do A s4 claim shop api; A s4 fail shop api "boom $i"; done; want 0 'HELD: api failed 3 times: boom 3' "3 failed tries hold the build"
A s4 claim shop api; want 4 'held' "held: nothing starts"
A s4 resume shop; want 0 'can start: api, ui' "resume: the parked and the failed step can start"
A s4 claim shop api; A s4 "done" shop api ok; A s3 claim shop ui
# shellcheck disable=SC2120  # part 2 passes --backup
O() { A shipper offer shop 7 --branch feat "$@"; }
O; want 1 'steps not done: ui' "no offer while a step is open"
A s3 park shop ui "again?"; A s3 claim shop ui; want 0 'yours' "a parked step is claimed again once answered"; A s3 "done" shop ui ok
A source init old --plan x --sessions 1 --hours 0.0000001 a; A source claim old a; want 4 'time budget' "time budget used up: held"
echo '{' > "$(dirname "$(find "$T/state" -name shop.json)")/broken.json"; A s1 status; want 0 'shop: plan' "a broken state file does not hide the other builds"

# ---------- offer ----------
R() { A rev review shop "${3:-$SHA}" "${2:-pass}" --risk "$1"; }
A nobody offer shop 7 --branch feat; want 1 'join first' "no offer from a session that has not joined"; O; want 1 '7 of 9 sessions joined' "no offer while a session has not joined"
A spare join shop; O; want 1 '8 of 9' "one session is still missing"
A s1 review shop "$SHA" pass --risk normal; want 1 'another session reviews' "a builder cannot review"
A s2 review shop "$SHA" pass --risk normal; want 1 'another session reviews' "a builder whose step was taken over cannot review"
R normal pass "${SHA:0:12}"; want 1 'full 40' "review names the full commit"
A rev leave shop; want 0 '8 of 8 sessions joined' "a session that never started is taken off the count"
A old join shop; want 1 'all 8 sessions' "one more is not counted as a missing one"; A old join shop --extra; want 0 '9 of 9' "--extra adds one"
R normal fail; O; want 1 'no passed review' "a failed review blocks"
R normal
echo 1 > "$T/checks"; O; want 1 'not green' "red checks block"; echo 0 > "$T/checks"
cfg '{"auto":{'"$ON"'}}'; O; want 1 'auto ship is off' "off by default"
echo '{"auto":{"ship":true}}' > .agent-stack.json; git add -A; git commit -qm on; git push -q origin feat
R normal pass "$(git rev-parse HEAD)"; O; want 1 'auto ship is off' "a branch cannot turn its own ship on"
git reset -q --hard "$SHA"; git push -qf origin feat; R normal
for c in '{"auto":true}' '{"auto":{"ship":true},"merge":"ask"}' '{"auto":{"ship":true,"windows":[1]}}'; do cfg "$c"; O; want 1 'is no object' "wrong type: $c"; done
for c in '"high":0' '"data":0' '"normal":-1' '"normal":false'; do cfg '{"auto":{"ship":true,"windows":{'"$c"'}}}'; O; want 1 'auto.windows' "a window that is refused: $c"; done
cfg '{"auto":{"ship":true},"merge":{"policy":"ask"}}'; O; want 1 'merge policy' "merge policy ask: the owner merges"
cfg '{"auto":{"ship":true,'"$ON"'}}'; git remote rename origin gitlab; O; want 1 "origin" "a remote that is not there: refused"
echo gitlab > "$T/remote"; O; want 0 "^Risk normal" "a remote with another name"; echo "-x" > "$T/remote"; O; want 1 "does not name this repo" "a remote name that is none"
rm "$T/remote"; git remote rename gitlab origin
git switch -q main; mkdir -p scripts; echo 'exit 1' > scripts/security-gate.sh; cfg '{"auto":{"ship":true}}'; O; want 1 'security gate' "the default branch's security gate blocks, also when the change has none"
git switch -q main; git rm -q scripts/security-gate.sh
cfg '{"auto":{"ship":true,'"$ON"'}}'
hd() { printf '{"branch":"%s","sha":"%s","base":"%s","state":"%s","fork":%s}\n' "$@" > "$T/head"; O; rm "$T/head"; }
hd other "$SHA" main open false; want 1 'not the reviewed change: branch other' "another pull request's number"
hd feat "${SHA/%?/0}x" main open false; want 1 'sha ' "a pull request at another commit"
hd feat "$SHA" dev open false; want 1 'base dev' "a pull request to another branch"
hd feat "$SHA" main open true; want 1 'fork True' "a pull request from a fork"
hd feat "$SHA" main merged false; want 1 'state merged' "a merged pull request"
echo oops > "$T/head"; O; rm "$T/head"; want 1 'does not say what PR 7 holds' "a forge that cannot say: no offer"
mv "$P/spare.jsonl" "$T/x"; O; want 1 'cannot read the transcript of session spare' "a joined session with no transcript: no offer"; mv "$T/x" "$P/spare.jsonl"
# shellcheck source=auto-build-part2.sh
. "$KIT/tests/auto-build-part2.sh"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
