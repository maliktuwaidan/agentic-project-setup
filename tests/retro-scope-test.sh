#!/usr/bin/env bash
# /retro scope (decision 47): every session the owner still sees, in every repo; archived and headless ones left out;
# adjustable by env and option; a session that went on after its audit comes back (temp HOME, synthetic transcripts).
# Usage: bash tests/retro-scope-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:?kit dir}" && pwd)"
[ -f "$KIT/hiccup_list.py" ] || { echo "usage: $0 <kit dir>"; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/retro-scope.XXXXXX")"; T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state"
unset CLAUDE_CONFIG_DIR AGENT_RETRO_SESSIONS AGENT_RETRO_DAYS
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
has() { if grep -qE -- "$2" <<<"$1"; then ok "$3"; else no "$3 (missing: $2)"; echo "$1" | sed 's/^/       /'; fi; }
hasnt() { if grep -qE -- "$2" <<<"$1"; then no "$3 (found: $2)"; else ok "$3"; fi; }
H() { python3 "$KIT/hiccups.py" "$@" 2>&1; }
rp() { H pending --project "$T/a" "$@"; }
B="$HOME/.claude/projects/p"; IDX="$XDG_STATE_HOME/agent-stack/hiccups"
mkdir -p "$B" "$T/a/.git/worktrees/wt" "$T/b/.git" "$T/far/wt"
echo "gitdir: $T/a/.git/worktrees/wt" > "$T/far/wt/.git"
cat > "$T/mk.py" <<'PY'
import datetime, json, os, sys, time
def tr(path, cwd, age=7200, app="cli", title=None, more=0, n=2):
    """One short session that ended `age` seconds ago; more: append one later prompt instead."""
    t = time.time() - age
    iso = lambda x: datetime.datetime.fromtimestamp(x, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
    rows = [{"type": "user", "cwd": cwd, "entrypoint": app, "timestamp": iso(t - (n - i) * 5), "uuid": f"{time.time()}{i}",
             "message": {"role": "user", "content": "x"}} for i in range(1, n + 1)]
    if not app: [r.pop("entrypoint") for r in rows]
    if title: rows.append({"type": "ai-title", "aiTitle": title})
    with open(path, "a" if more else "w") as fh: fh.write("".join(json.dumps(r) + "\n" for r in rows))
    os.utime(path, (t, t))
PY
py() { python3 - "$T" "$B"; }
py <<'PY'
import sys; T, B = sys.argv[1:3]; sys.path.insert(0, T); from mk import tr
for i in range(7): tr(f"{B}/s{i}.jsonl", T + "/a", 7200 + i * 60)
tr(f"{B}/old.jsonl", T + "/a", 60 * 86400); tr(f"{B}/wt.jsonl", T + "/far/wt"); tr(f"{B}/other.jsonl", T + "/b")
tr(f"{B}/fresh.jsonl", T + "/a", 60)
PY
H scan >/dev/null

echo "default: every session, every repo"
out="$(H pending)"; has "$out" '^other ' "a session of another repo is listed"; has "$out" '^s6 ' "more than 5 sessions are listed"
has "$out" '^old ' "also one changed 60 days ago"; hasnt "$out" '^fresh ' "changed a minute ago: waits"
out="$(rp)"; hasnt "$out" '^other ' "--project: this repo only"; has "$out" '^wt ' "a linked worktree outside the repo belongs to the repo"
rm -r "$T/far"; touch -d '2 hours ago' "$B/wt.jsonl"; H scan >/dev/null; has "$(rp)" '^wt ' "still so when that worktree is gone"

python3 - "$IDX" <<'PY'
import glob, json, os, sys
src = glob.glob(sys.argv[1] + "/a-*/index.json")[0]; r = dict(json.load(open(src))["s0"]); r.pop("app"); os.makedirs(sys.argv[1] + "/stale-1")
json.dump({"s0": r}, open(sys.argv[1] + "/stale-1/index.json", "w"))   # the same session, also in an index of an older kit
PY
H scan >/dev/null; [ "$(H pending | grep -c '^s0 ')" = 1 ] && grep -q '^{}$' "$IDX/stale-1/index.json" && ok "a second, outdated row goes away" || no "outdated row kept"

echo "adjustable"
all="$(rp --count)"; [ "$all" = 9 ] && ok "count: $all" || no "count: $all"
has "$(AGENT_RETRO_SESSIONS=3 rp)" "3 of 9 shown" "AGENT_RETRO_SESSIONS=3 lists 3 and says so"
[ "$(AGENT_RETRO_SESSIONS=3 rp --count)" = 9 ] && ok "--count still tells the full number" || no "--count with a limit"
hasnt "$(AGENT_RETRO_SESSIONS=3 rp --limit all)" "shown" "--limit all wins over the setting"
hasnt "$(AGENT_RETRO_DAYS=30 rp)" '^old ' "AGENT_RETRO_DAYS=30 leaves the old one out"
has "$(AGENT_RETRO_DAYS=30 rp --days all)" '^old ' "--days all wins over the setting"
has "$(AGENT_RETRO_SESSIONS=five rp)" "not a number" "a typo stops, it does not audit less"

echo "audited once, again when it went on"
H "done" s1 s2 >/dev/null; touch -d '2 hours ago' "$B/s1.jsonl"; H scan >/dev/null
hasnt "$(rp)" '^s[12] ' "audited and only touched: not pending again"
py <<'PY'
import glob, json, sys; T, B = sys.argv[1:3]; sys.path.insert(0, T); from mk import tr
tr(f"{B}/s1.jsonl", T + "/a", 3000, more=1)
for p in glob.glob(T + "/home/.local/state/agent-stack/hiccups/a-*/index.json"):
    d = json.load(open(p)); d["s2"].pop("audited_on"); d["s2"].pop("audited_end"); json.dump(d, open(p, "w"))
PY
H scan >/dev/null; out="$(rp)"; has "$out" '^s1 ' "went on after its audit: pending again"
has "$out" '^s2 ' "audit mark with no date (older kit): audited again"
mv "$B/s3.jsonl" "$T/"; hasnt "$(rp)" '^s3 ' "a deleted session is not pending"; mv "$T/s3.jsonl" "$B/"
python3 - "$KIT" <<'PY' && ok "row limit never drops a session that still exists" || no "row limit"
import sys; sys.path.insert(0, sys.argv[1]); import hiccups as h
idx = {f"a{i}": {"audited": True, "end": i} for i in range(260)}
h.prune("x", idx, {f"a{i}" for i in range(40)}); assert len(idx) == 200 and all(f"a{i}" in idx for i in range(40))
PY

echo "only sessions in the owner's list"
py <<'PY'
import sys; T, B = sys.argv[1:3]; sys.path.insert(0, T); from mk import tr
D = "claude-desktop"
tr(f"{B}/d-act.jsonl", T + "/b", 9000, D, "Fix login"); tr(f"{B}/d-arch.jsonl", T + "/b", 9600, D, "Old work")
tr(f"{B}/d-time.jsonl", T + "/b", 20000, D); tr(f"{B}/d-lost.jsonl", T + "/b", 30000, D, "Nowhere")
tr(f"{B}/d-twin1.jsonl", T + "/b", 40000, D, "Twin"); tr(f"{B}/d-twin2.jsonl", T + "/b", 50000, D, "Twin")
tr(f"{B}/d-same.jsonl", T + "/b", 60000, D, "Same"); tr(f"{B}/head.jsonl", T + "/b", 8000, "sdk-cli"); tr(f"{B}/noapp.jsonl", T + "/b", 8000, "")
PY
H scan >/dev/null; out="$(H pending)"
hasnt "$out" '^d-' "no Desktop list given: Desktop sessions are not listed"; has "$out" 'left out: 7, Desktop session' "and it says how many"
has "$out" 'left out: 1, not in your session list' "claude -p runs are left out"; has "$out" '^noapp ' "an unnamed app is still audited"
n="$(H pending --project "$T/b" --count)"; [ "$n" = 9 ] && ok "count includes sessions that need the list" || no "count with unknown: $n"
py > "$T/list.json" <<'PY'
import datetime, json, sys, time; T = sys.argv[1]; now = time.time()
def e(i, title, age, arch, iso=False, cwd=T + "/b"):
    t = now - age
    return {"sessionId": f"local_{i}", "title": title, "cwd": cwd, "isArchived": arch, "isRunning": False,
            "lastActivityAt": datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat().replace("+00:00", "Z") if iso else t * 1000}
print(json.dumps([e(1, "Fix login", 100, False), e(2, "Old work", 100, True), e(3, "Renamed", 20010, False, True),
    e(4, "Twin", 40005, False), e(5, "Twin", 50005, True), e(6, "Same", 10, False), e(7, "Same", 20, True), e(8, "Nowhere", 30000, False, cwd=T + "/a")]))
PY
has "$(H listed "$T/list.json")" "8 sessions, 3 archived" "list accepted"
out="$(H pending)"; has "$out" '^d-act ' "active in the list: audited (by title)"; has "$out" '^d-time ' "matched by last activity when renamed"
hasnt "$out" '^d-arch ' "archived: left out"; has "$out" '^d-twin1 ' "same title twice: the time decides"; hasnt "$out" '^d-twin2 ' "and the archived twin stays out"
hasnt "$out" '^d-same ' "entries that disagree: no guess"; hasnt "$out" '^d-lost ' "same title in another folder is no match"
has "$out" 'left out: 2, archived' "says how many are archived"
has "$(echo '{"x": 1}' | H listed -)" "not a session list" "something else is refused"; has "$(H pending)" '^d-act ' "and the good list stays"
python3 - "$XDG_STATE_HOME/agent-stack/desktop-sessions.json" <<'PY'
import json, sys; p = sys.argv[1]; d = json.load(open(p)); d["at"] -= 4000; json.dump(d, open(p, "w"))
PY
hasnt "$(H pending)" '^d-' "a list older than an hour does not count"

echo "retro-scope: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
