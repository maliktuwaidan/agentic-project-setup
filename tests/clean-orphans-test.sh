#!/usr/bin/env bash
# agent-clean sessions --orphans: Desktop transcripts that no fresh session list names (temp HOME, a stub `claude`).
# Usage: bash tests/clean-orphans-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:?kit dir}" && pwd)"
[ -f "$KIT/clean_git.py" ] || { echo "usage: $0 <kit dir>"; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/clean-orph.XXXXXX")"; T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.claude/projects/po" "$T/bin"
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" PATH="$T/bin:$PATH"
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
python3 - "$HOME" <<'PY'
import json, os, sys, time
H = sys.argv[1]; D = H + "/.claude/projects/po"; now = time.time()
for sid, days in (("o-old", 30), ("o-old2", 20), ("o-mid", 10), ("o-young", 1), ("o-match", 30), ("o-cur", 30)):
    open(f"{D}/{sid}.jsonl", "w").write(json.dumps({"entrypoint": "claude-desktop", "cwd": "/w", "type": "user", "timestamp": now - days * 86400}) + "\n" + json.dumps({"type": "ai-title", "aiTitle": sid}) + "\n")
    os.utime(f"{D}/{sid}.jsonl", (now - days * 86400,) * 2)
os.makedirs(f"{D}/o-old/subagents"); open(f"{D}/o-old/subagents/a.jsonl", "w").write("x" * 100)
open(f"{D}/c-old.jsonl", "w").write(json.dumps({"entrypoint": "cli", "cwd": "/w"}) + "\n"); os.utime(f"{D}/c-old.jsonl", (now - 9e6,) * 2)
json.dump([{"cliSessionId": "o-match", "isArchived": False, "cwd": "/w", "title": "o-match"}], open(H + "/list.json", "w"))
PY
LS="$XDG_STATE_HOME/agent-stack/desktop-sessions.json"
has "$(C sessions --orphans)" 'needs a session list' "no list: refused"
python3 "$KIT/hiccups.py" listed "$HOME/list.json" >/dev/null
has "$(C sessions --orphans)" 'includes archived' "list made without --archived: refused"
python3 "$KIT/hiccups.py" listed --archived "$HOME/list.json" >/dev/null
out="$(C sessions --orphans)"
has "$out" '^DELETE +o-old$' "old orphan listed"; has "$out" '^DELETE +o-old2$' "second old orphan listed"
has "$out" '^2 orphan sessions older than 14 days, ' "count and size"
for s in o-mid o-young o-match o-cur c-old; do has "$(grep -c "$s" <<<"$out")" '^0$' "$s not listed"; done
yes_ "dry run deletes nothing" test -f "$D/o-old.jsonl"
has "$(C sessions --orphans --days 5)" '^DELETE +o-mid$' "--days 5 adds the 10 day old one"
C sessions --orphans --yes >/dev/null
not_ "--yes deletes the old ones and their subagents" test -e "$D/o-old.jsonl" -o -e "$D/o-old2.jsonl" -o -e "$D/o-old"
yes_ "--yes keeps the rest" test -f "$D/o-mid.jsonl" -a -f "$D/o-young.jsonl" -a -f "$D/o-match.jsonl" -a -f "$D/o-cur.jsonl" -a -f "$D/c-old.jsonl"
python3 - "$LS" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["at"] -= 7200; json.dump(d, open(sys.argv[1], "w"))
PY
has "$(C sessions --orphans)" 'needs a session list' "stale list: refused"
echo "clean-orphans: $pass passed, $fail failed"; [ "$fail" -eq 0 ]
