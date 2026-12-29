#!/usr/bin/env bash
# agent-clean sessions --orphans: Desktop transcripts that no fresh session list names (temp HOME, a stub `claude`).
# Usage: bash tests/clean-orphans-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:?kit dir}" && pwd)"
[ -f "$KIT/clean_git.py" ] || { echo "usage: $0 <kit dir>"; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/clean-orph.XXXXXX")"; T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
W="$T/w"
mkdir -p "$T/home/.claude/projects/po" "$T/bin" "$W/sub" "$W/.claude/worktrees/x" "$T/else" "$T/repo"
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" PATH="$T/bin:$PATH"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CONFIG_DIR CLAUDE_CODE_SESSION_ID XDG_CONFIG_HOME
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
has() { if grep -qE -- "$2" <<<"$1"; then ok "$3"; else no "$3 (missing: $2)"; echo "$1" | sed 's/^/       /'; fi; }
yes_() { if "${@:2}" >/dev/null 2>&1; then ok "$1"; else no "$1"; fi; }
not_() { if "${@:2}" >/dev/null 2>&1; then no "$1"; else ok "$1"; fi; }
C() { CLAUDE_CODE_SESSION_ID=o-cur python3 "$KIT/clean.py" "$@" 2>&1; }
D="$HOME/.claude/projects/po"
printf '#!/bin/sh\n[ "$1" = agents ] && echo "[]"\nexit 0\n' > "$T/bin/claude"; chmod 755 "$T/bin/claude"
git -C "$T/repo" init -q -b main && git -C "$T/repo" commit -q --allow-empty -m init && git -C "$T/repo" branch feat/x
python3 - "$HOME" "$W" "$T" <<'PY'
import json, os, sys, time
H, W, T = sys.argv[1:]; D = H + "/.claude/projects/po"; now = time.time()
rows = [(s, d, W, True) for s, d in (("o-old", 30), ("o-old2", 20), ("o-mid", 10), ("o-young", 1), ("o-match", 30), ("o-cur", 30), ("o-before", 45))]
rows += [("o-untitled", 31, W + "/sub", False), ("o-untitled2", 31, T + "/else", False), ("o-wt", 30, W + "/.claude/worktrees/x", True), ("o-git", 30, T + "/repo", True)]
for sid, days, cwd, titled in rows:
    first = {"entrypoint": "claude-desktop", "cwd": cwd, "type": "user", "timestamp": now - days * 86400, "gitBranch": "feat/x"}
    open(f"{D}/{sid}.jsonl", "w").write(json.dumps(first) + "\n" + (json.dumps({"type": "ai-title", "aiTitle": sid}) + "\n" if titled else ""))
    os.utime(f"{D}/{sid}.jsonl", (now - days * 86400,) * 2)
os.makedirs(f"{D}/o-old/subagents"); open(f"{D}/o-old/subagents/a.jsonl", "w").write("x" * 100)
open(f"{D}/c-old.jsonl", "w").write(json.dumps({"entrypoint": "cli", "cwd": W}) + "\n"); os.utime(f"{D}/c-old.jsonl", (now - 9e6,) * 2)
os.symlink(D + "/nowhere", f"{D}/o-gone.jsonl")   # a transcript that vanishes mid-run
e = {"cliSessionId": "o-match", "isArchived": False, "cwd": W, "title": "o-match", "lastActivityAt": (now - 40 * 86400) * 1000}
wt = {"sessionId": "local_1", "isArchived": False, "cwd": W, "title": "o-wt", "lastActivityAt": (now - 3600) * 1000}
json.dump([e, wt], open(H + "/list.json", "w"))
json.dump([{**e, "lastActivityAt": now * 1000}, wt], open(H + "/young.json", "w"))
PY
LS="$XDG_STATE_HOME/agent-stack/desktop-sessions.json"
has "$(C sessions --orphans)" 'needs a session list' "no list: refused"
python3 "$KIT/hiccups.py" listed "$HOME/list.json" >/dev/null
has "$(C sessions --orphans)" 'includes archived' "list made without --archived: refused"
python3 "$KIT/hiccups.py" listed --archived "$HOME/young.json" >/dev/null
out="$(C sessions --orphans --yes)"
has "$out" 'higher limit' "list that does not reach past the cut: refused"
yes_ "a short list deletes nothing" test -f "$D/o-old.jsonl"
python3 "$KIT/hiccups.py" listed --archived "$HOME/list.json" >/dev/null
has "$(C sessions --orphans --days 50)" 'higher limit' "a list newer than --days 50: refused"
for n in 0 -3; do
  has "$(C sessions --orphans --days "$n" --yes)" 'days' "--days $n: refused"
done
yes_ "--days 0 deletes nothing" test -f "$D/o-young.jsonl" -a -f "$D/o-old.jsonl"
out="$(C sessions --orphans)"
has "$out" '^DELETE +o-old$' "old orphan listed"; has "$out" '^DELETE +o-old2$' "second old orphan listed"
has "$out" '^DELETE +o-untitled2$' "untitled orphan whose folder no listed session shares"
has "$out" '^KEEP +o-untitled  no title, a listed session shares its folder' "untitled in a listed folder kept"
has "$out" '^4 orphan sessions older than 14 days, ' "count and size"
has "$out" 'only covers sessions of the connection' "says the list covers one connection"
has "$out" '^KEEP +o-before  older than every session in the list' "older than the oldest listed session: the list may end before it, kept"
for s in o-mid o-young o-match o-cur c-old o-wt o-gone; do has "$(grep -c "$s" <<<"$out")" '^0$' "$s not listed"; done
yes_ "dry run deletes nothing" test -f "$D/o-old.jsonl"
has "$(C sessions --orphans --days 5)" '^DELETE +o-mid$' "--days 5 adds the 10 day old one"
not_ "dry run saves no branches" test -f "$XDG_STATE_HOME/agent-stack/clean/branches.json"
cp "$D/o-old.jsonl" "$D/o-todo.jsonl"
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"text","text":"**TODO**\n\n|#|Todo|\n|-|-|\n|1|call owner|"}]}}' >> "$D/o-todo.jsonl"; touch -r "$D/o-old.jsonl" "$D/o-todo.jsonl"
has "$(C sessions --orphans --yes)" '^KEEP +o-todo  1 open TODO row' "an orphan with open rows is kept"
yes_ "its transcript is still there" test -f "$D/o-todo.jsonl"
not_ "--yes deletes the old ones and their subagents" test -e "$D/o-old.jsonl" -o -e "$D/o-old2.jsonl" -o -e "$D/o-old" -o -e "$D/o-untitled2.jsonl" -o -e "$D/o-git.jsonl"
yes_ "--yes keeps the rest" test -f "$D/o-mid.jsonl" -a -f "$D/o-young.jsonl" -a -f "$D/o-match.jsonl" -a -f "$D/o-cur.jsonl" -a -f "$D/c-old.jsonl" -a -f "$D/o-untitled.jsonl" -a -f "$D/o-wt.jsonl"
has "$(cat "$XDG_STATE_HOME/agent-stack/clean/branches.json" 2>&1)" 'feat/x' "branches of a deleted orphan are saved"
if [ "$(id -u)" != 0 ]; then   # root reads it anyway
  cp -p "$D/o-todo.jsonl" "$D/o-locked.jsonl"; chmod 000 "$D/o-locked.jsonl"
  out="$(C sessions --orphans --yes)"
  has "$out" '^KEEP +o-locked  cannot read transcript' "an unreadable orphan is kept"; has "$out" '^KEEP +o-todo  1 open TODO row' "the batch goes on after it"
  rm -f "$D/o-locked.jsonl"
fi
cp -p "$D/o-todo.jsonl" "$D/o-plain.jsonl"; mkdir "$D/o-todo"; echo "o-todo o-plain: call owner" > "$D/o-todo/open.md"
has "$(C sessions --orphans --yes --open-saved "$D/o-todo/open.md")" 'inside a session that would be deleted.*nothing changed' "a saved file in an orphan's own folder: refused"
yes_ "the refusal deletes nothing" test -f "$D/o-todo.jsonl" -a -f "$D/o-todo/open.md" -a -f "$D/o-plain.jsonl"
echo "o-plain: call owner" > "$T/open.md"
out="$(C sessions --orphans --yes --open-saved "$T/open.md")"
has "$out" '^KEEP +o-todo  .*does not name this session' "an orphan the saved file does not name is kept"; has "$out" '^DELETED +o-plain$' "the one it names is deleted"
yes_ "the kept one is still there" test -f "$D/o-todo.jsonl"
echo "o-todo: call owner" > "$T/open.md"
has "$(C sessions --orphans --yes --open-saved "$T/open.md")" '^DELETED +o-todo$' "named in the saved file: deleted"
not_ "its transcript and folder are gone" test -e "$D/o-todo.jsonl" -o -e "$D/o-todo"
python3 - "$LS" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["at"] -= 7200; json.dump(d, open(sys.argv[1], "w"))
PY
has "$(C sessions --orphans)" 'needs a session list' "stale list: refused"
python3 - "$LS" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["at"] += 7200 + 86400; json.dump(d, open(sys.argv[1], "w"))
PY
has "$(C sessions --orphans)" 'needs a session list' "a kept list dated in the future: refused"
echo "clean-orphans: $pass passed, $fail failed"; [ "$fail" -eq 0 ]
