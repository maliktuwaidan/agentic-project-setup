# agent-hiccups listed without a file, and done by a unique start of an id. Sourced by hiccups-test.sh (its ok, no, has, hasnt, H, T).
echo "listed from the running session's own transcript"
mkdir -p "$T/ls/repo/.git"
LS() { (cd "$T/ls/repo" && CLAUDE_CODE_SESSION_ID="$SID" CLAUDE_CONFIG_DIR="$T/ls/cfg" XDG_STATE_HOME="$T/ls/state" "${H[@]}" listed "$@" 2>&1); }
kept() { python3 -c 'import json, sys, time; d = json.load(open(sys.argv[1])); print(d["archived"], len(d["sessions"]), round((time.time() - d["at"]) / 60))' "$T/ls/state/agent-stack/desktop-sessions.json"; }
# fx AGE_MIN|none INPUT ARCHIVED VISIBLE [RESULT]: one list call and its result (rows, then plain text; or RESULT) in the transcript of $SID. TOOL: another tool; ERR=1: marked as an error; LATE: minutes the answer comes after the call
ALL='{"limit": 200, "include_archived": true}'
fx() { python3 - "$T/ls" "$SID" "${TOOL:-mcp__ccd_session_mgmt__list_sessions}" "$@" <<'EOF'
import datetime, json, os, sys, uuid
E = os.environ
T, sid, tool, age, inp, arch, vis = sys.argv[1:8]
rows = [{"sessionId": f"local_{i}", "title": f"t{i}", "cwd": "/srv/x", "isArchived": i < int(arch)} for i in range(int(arch) + int(vis))]
out = sys.argv[8] if len(sys.argv) > 8 else json.dumps(rows, indent=1) + "\n\nOnly sessions of this connection are shown."
ts = lambda late=0: {} if age == "none" else {"timestamp": (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=float(age) - late)).isoformat().replace("+00:00", "Z")}
use = {"type": "tool_use", "id": f"toolu_{uuid.uuid4().hex}", "name": tool, "input": json.loads(inp)}
res = {"type": "tool_result", "tool_use_id": use["id"], "content": [{"type": "text", "text": out}], **({"is_error": True} if E.get("ERR") else {})}
p = os.path.join(T, "cfg/projects/x", sid + ".jsonl"); os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p, "a") as fh:
    for role, b, late in (("assistant", use, 0), ("user", res, float(E.get("LATE", 0)))):
        fh.write(json.dumps({"type": role, "cwd": os.path.join(T, "repo"), **ts(late), "message": {"role": role, "content": [b]}}) + "\n")
EOF
}
refused() { o="$(LS "${@:3}")"; r=$?; [ "$r" = 1 ] && has "$o" "agent-hiccups: $2" "$1" || no "$1: exit $r, $o"; }

SID=good; fx 5 "$ALL" 1 1
SID=""; refused "no session id: refused, though another transcript has a list" "no transcript of the running session"
has "$o" "FILE" "and it says to pass a file"
SID=none; refused "no transcript of this session: refused" "no transcript of the running session"
SID=never; TOOL=mcp__other__list_sessions fx 5 "$ALL" 1 1; TOOL=Read fx 5 "$ALL" 1 1
refused "the same tool name of another server, and a list printed by another tool, do not count" "no session list call"
SID=group; fx 9 "$ALL" 1 1; fx 5 '{"limit": 200, "include_archived": true, "group": "g"}' 1 1
refused "a list of one group is refused, an older whole one is not taken" "the newest list is filtered"
hasnt "$o" "FILE" "a refused list is not offered as a file"
SID=linked; fx 5 '{"limit": 200, "include_archived": true, "linked": true}' 1 1; refused "a list of linked sessions is refused" "the newest list is filtered"
SID=limit; fx 5 '{"limit": 3, "include_archived": true}' 1 2; refused "as many rows as the limit: refused" "the newest list may be cut"
SID=limit20; fx 5 '{"include_archived": true}' 1 19; refused "no limit given: 20 rows are refused" "the newest list may be cut"
SID=bad; fx 9 "$ALL" 1 1; fx 5 "$ALL" 0 0 "Error: not connected"; refused "newest call unreadable: refused, an older good one is not taken" "the newest list call has no readable answer"
SID=error; fx 9 "$ALL" 1 1; ERR=1 fx 5 "$ALL" 1 1; refused "an answer marked as an error is refused, though it reads as a list" "the newest list call has no readable answer"
SID=empty; fx 5 "$ALL" 0 0; refused "an empty list is refused" "the newest list call has no readable answer"
SID=old; fx 61 "$ALL" 1 1; refused "a list older than 1 hour is refused" "the newest list is not from the last hour"
SID=future; fx 9 "$ALL" 1 1; fx -5 "$ALL" 1 1; refused "a list from the future is refused" "the newest list is not from the last hour"
SID=late; LATE=-70 fx 5 "$ALL" 1 1; refused "an answer older than 1 hour is refused, though its call is new" "the newest list is not from the last hour"
SID=notime; fx 9 "$ALL" 1 1; fx none "$ALL" 1 1; refused "a list without a time is refused" "the newest list is not from the last hour"
[ -e "$T/ls/state/agent-stack/desktop-sessions.json" ] && no "nothing kept after a refusal" || ok "nothing kept after a refusal"

SID=skew; fx -0.5 "$ALL" 1 1; has "$(LS)" "2 sessions, 1 archived" "30 s of clock difference are allowed"
SID=order; fx 40 "$ALL" 2 1; fx 45 "$ALL" 3 3; SID=foreign; fx 1 "$ALL" 4 4; SID=order
has "$(LS)" "for 20 min: 3 sessions, 2 archived" "the newest list wins by time, not by line, and another session's newer one is ignored"
[ "$(kept)" = "True 3 40" ] && ok "kept with the list's own time" || no "kept: $(kept)"
SID=asked; fx 30 "$ALL" 0 2; LS >/dev/null; [ "$(kept)" = "True 2 30" ] && ok "asked with archived ones, none there: kept as asked with them" || no "kept: $(kept)"
SID=unasked; fx 20 '{"limit": 50}' 1 3; refused "--archived is refused when the list was asked without archived ones" "the newest list was asked without archived" --archived
[ "$(kept)" = "True 2 30" ] && ok "and the earlier list stays" || no "after a refused --archived: $(kept)"
LS >/dev/null; [ "$(kept)" = "False 4 20" ] && ok "asked without archived ones, a row says archived: not kept as asked with them" || no "kept: $(kept)"
SID=odd; fx 10 "$ALL" 1 4
python3 - "$T/ls/cfg/projects/x/odd.jsonl" <<'EOF'
import json, sys
name = "mcp__ccd_session_mgmt__list_sessions"
odd = [[], "x", {"type": "user", "message": "hi"}, {"type": "user", "message": ["hi"]}, {"type": "assistant", "message": {"content": ["x", None, {"type": "tool_use"}]}},
       {"type": "assistant", "timestamp": 5, "message": {"content": [{"type": "tool_use", "id": ["a"], "name": name, "input": "x"}]}},
       {"type": "user", "timestamp": {}, "message": {"content": [{"type": "tool_result", "tool_use_id": {"a": 1}, "content": 7}]}},
       {"type": "request-copy", "message": {"content": [{"type": "tool_use", "id": "old", "name": name, "input": {}}]}}]   # Claude Code repeats old calls in records without a time
with open(sys.argv[1], "a") as fh:
    fh.write("not json\n" + "".join(json.dumps(d) + "\n" for d in odd))
EOF
has "$(LS)" "5 sessions, 1 archived" "records with an odd shape are passed over"

echo "done by the start of an id"
dn() { XDG_STATE_HOME="$T/dn" "${H[@]}" "done" "$@" 2>&1; }
marks() { python3 -c 'import json, sys; print(*sorted(k for k, r in json.load(open(sys.argv[1])).items() if r["audited"]))' "$T/dn/agent-stack/hiccups/x-000000/index.json"; }
mkdir -p "$T/dn/agent-stack/hiccups/x-000000"
python3 -c 'import json; print(json.dumps({k: {"end": 1, "ids": [], "audited": False, "fp": []} for k in ("abcd1", "abcd2", "abcd23", "cdef45")}))' > "$T/dn/agent-stack/hiccups/x-000000/index.json"
o="$(dn abcd)"; r=$?; [ "$r" = 1 ] && has "$o" "abcd23" "done: several matches are listed, exit 1" || no "done abcd: exit $r, $o"
o="$(dn cde)"; r=$?; [ "$r" = 1 ] && has "$o" "at least 4" "done: a start under 4 characters is refused" || no "done cde: exit $r, $o"
dn "" >/dev/null; [ $? = 1 ] && ok "done: an empty id is refused" || no "done: empty id"
[ -z "$(marks)" ] && ok "done: an ambiguous, short or empty id marks nothing" || no "marked: $(marks)"
has "$(dn cdef)" "audited: cdef45" "done: a unique start, the full id is printed"
dn abcd2 >/dev/null; [ "$(marks)" = "abcd2 cdef45" ] && ok "done: an exact id wins over a start" || no "marked: $(marks)"

echo "A15 a refusal of the CPU gate"
GAP() { HOME="$T/gap" XDG_STATE_HOME="$T/gap/state" "${H[@]}" "$@" 2>&1; }
# gap CASE...: "SESSION y|n TRIGGER what"
gap() { local c; for c in "$@"; do set -- $c; fired "$(GAP show "$1")" "$3" && r=y || r=n; [ "$r" = "$2" ] && ok "$3 $4: $2" || no "$3 $4: want $2, got $r"; done; }
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 - "$T/gap/.claude/projects/-a" <<'EOF'
import sys, time
from hiccup_fixtures import S
hold = "CPU gate: waited 600 s in the queue, the server is still over a limit. CPU 90% (limit 60%), memory 10% (limit 70%)."
low = "CPU gate: not started, memory is low"
hook = "PreToolUse:Bash hook error: "
for sid, n, name, cmd, res, err in (
        ("gate1", 4, "Agent", None, hold, True), ("gate2", 1, "Bash", "make all", hook + hold, True), ("gate3", 1, "Bash", "make all", hook + low, True),
        ("gate4", 1, "Bash", "git push -f", hook + f'no force push. Refused text: "{hold}"', True), ("gate5", 1, "Bash", "make all", "CPU gate: waited 600 s in the queue, then ran.\nbuilt", False),
        ("gate6", 1, "Bash", "cat gate.log", hold, False), ("gate7", 1, "Bash", "cat gate.log missing", f"Exit code 1\n{hook}{hold}", True)):
    w = S(sid, "/tmp/repo-x", time.time() - 7200); w.prompt("build it")
    for _ in range(n):
        w.call(name, {"command": cmd} if cmd else {"prompt": "p"}, res, err)
    w.say("ok"); w.save(f"{sys.argv[1]}/{sid}.jsonl")
EOF
GAP scan >/dev/null
gap "gate1 y A15 refused-after-the-queue" "gate2 y A15 refused-with-the-hook-prefix" "gate3 y A15 refused-for-memory" "gate4 n A15 another-hook-quotes-it" \
    "gate5 n A15 held-then-ran" "gate6 n A15 file-that-holds-the-text" "gate7 n A15 failed-read-of-that-file" \
    "gate1 n A1 sent-again-by-design" "gate1 n A2 sent-again-by-design" "gate1 n A3 sent-again-by-design"
has "$(GAP show gate1)" "refused by the CPU gate x4" "A15: each refusal is counted"
has "$(GAP triggers)" "refused by the CPU gate" "triggers: A15 is listed"

echo "A16 calls that got no verdict"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 - "$T/gap/.claude/projects/-a" <<'EOF'
import sys, time
from hiccup_fixtures import S
P = sys.argv[1]
no = "The server-side auto mode classifier gave no verdict for Bash: another call in this response was changed after auto mode reviewed it."
for sid, main, agent, res, err in (("verd1", 2, 0, no, True), ("verd2", 1, 0, no, True), ("verd3", 1, 1, no, True), ("verd4", 3, 0, no, False), ("verd5", 3, 0, "Exit code 1\n" + no, True)):
    w = S(sid, "/tmp/repo-x", time.time() - 7200); w.prompt("look")
    for i in range(main):   # verd4, verd5: a file that holds the text
        w.call("Bash", {"command": f"cat notes{i}"}, res, err)
    w.say("ok"); w.save(f"{P}/{sid}.jsonl")
    if agent:
        a = S(sid, "/tmp/repo-x", time.time() - 7100); a.prompt("look"); a.call("Bash", {"command": "ls"}, res, err); a.save(f"{P}/{sid}/subagents/agent-v.jsonl")
EOF
GAP scan >/dev/null
gap "verd1 y A16 two-in-a-session" "verd2 n A16 one-is-under-the-threshold" "verd3 y A16 one-in-main-one-in-an-agent" "verd4 n A16 good-call-that-shows-the-text" \
    "verd5 n A16 failed-read-of-the-text" "verd1 n A1 no-failed-run" "verd1 n A2 no-failed-run" "verd1 n A15 no-gate-refusal"
has "$(GAP show verd1)" "cat notes1" "A16: the evidence names the call"
has "$(GAP triggers)" "calls with no verdict" "triggers: A16 is listed"

echo "A18 a call that waited before it started"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 - "$T/gap/.claude/projects/-a" <<'EOF'
import sys, time
from hiccup_fixtures import S
P = sys.argv[1]
def new(sid):
    w = S(sid, "/tmp/repo-x", time.time() - 7200); w.prompt("look"); return w
for sid, start, wait, by in (("start1", 60, 2, "config"), ("start2", 59, 2, "config"), ("start3", 90, 2, "user_temporary"), ("start4", None, 90, "config")):
    w = new(sid); w.call("Bash", {"command": "git status"}, start=start, wait=wait); w.lines[-1]["permissionDecision"] = {"decision": "accept", "source": by}
    w.say("ok"); w.save(f"{P}/{sid}.jsonl")
w = new("start5")   # two calls of one message, run one after another: the second waited for the first, not in a queue
w.rec({"type": "assistant", "message": {"id": "m", "content": [{"type": "tool_use", "id": i, "name": "Bash", "input": {"command": f"make {i}"}} for i in "ab"]}})
for i, began, ran in (("a", 1, 100), ("b", 2, 1)):
    w.rec({"type": "call-started", "toolUseId": i, "name": "Bash"}, began)
    w.rec({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": i, "content": "ok"}]}}, ran)
w.say("ok"); w.save(f"{P}/start5.jsonl")
w = new("start6")   # a made-up shape: no real agent transcript has a call-started record yet, so A18 sees no waits there
w.say("ok"); w.save(f"{P}/start6.jsonl")
a = new("start6"); a.call("Read", {"file_path": "/tmp/x"}, start=300, wait=1); a.save(f"{P}/start6/subagents/agent-q.jsonl")
EOF
GAP scan >/dev/null
gap "start1 y A18 60-s-before-a-2-s-call" "start1 n A8 the-command-was-short" "start2 n A18 59-s" "start3 n A18 the-owner-answered-a-card" "start4 n A18 no-start-record" \
    "start5 n A18 ran-after-the-call-beside-it" "start6 y A18 agent-file-with-a-start-record-not-seen-in-real-ones-yet"
has "$(GAP show start1)" "waited 60 s to start: git status" "A18: the evidence has the seconds and the call"
has "$(GAP triggers)" "waited to start" "triggers: A18 is listed"

echo "first edit: a file written by a shell call"
while IFS=$'\t' read -r r what; do [ "$r" = same ] && ok "first edit: $what" || no "first edit: $what ($r)"; done < <(
PYTHONPATH="$KIT:$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 - "$T/gap/.claude/projects/-a" 2>&1 <<'PY'
import sys, time
from hiccup_fixtures import S
from hiccup_rules import analyse
writes = ["sed -i 's/a/b/' app.py", "cd /srv/x && sed -E -i.bak 's/a/b/' app.py", "grep -l old src | xargs sed -i 's/old/new/'", "perl -0pi -e 's/a/b/' app.py",
          "git apply fix.diff", "git -C /srv/x apply fix.diff", "patch -p1 < fix.diff", "python3 - <<'EOF'\np = 'app.py'\nopen(p, 'w').write('x')\nEOF",
          "python3 -c \"import pathlib; pathlib.Path('a.py').write_text('x')\"", "python3 -c 'fh = open(str(p), mode=\"a\")'", "node -e 'out.write(\"x\")'",
          "cat > app.py <<'EOF'\nprint(1)\nEOF", "cat <<'EOF' > \"src/my app.py\"\nprint(1)\nEOF", "printf 'x\\n' >> notes.md", "printf x | tee -a notes.md"]
reads = ["sed -n '1,5p' app.py", "grep -n 'sed -i' run.sh", "grep -rn '> app.py' . 2>/dev/null", "npm test 2>&1 | tail -5", "npm test > /tmp/out.txt 2>&1", "npm test 2>&1 | tee /tmp/out.txt",
         "npm test 2>&1 | tee build.log", "make check &> /dev/null", "ls > \"$OUT\"", "ls > /home/u/scratchpad/ls.txt", "cd /tmp/w && ls > ls.txt", "git apply --check fix.diff", "patch --dry-run -p1 < fix.diff",
         "python3 -c \"print(open('a.py').read().replace('b', 'a'))\"", "python3 -c 'import sys; sys.stdout.write(\"x\")'", "python3 -m pytest -q; grep -n 'fh.write(' app.py",
         "cat <<'EOF'\na > b.py\nEOF", "awk '$1 > 5' data.txt", "git log --format='%an -> %s'", "ls  # a > b.py", "echo a 1>&2"]
def one(sid, cmd, res="ok", err=False):
    w = S(sid, "/srv/x", time.time() - 7200); w.prompt("go"); w.call("Read", {"file_path": "/srv/x/app.py"}); w.call("Bash", {"command": cmd}, res, err)
    w.say("ok"); p = f"{sys.argv[1]}/{sid}.jsonl"; w.save(p)
    return analyse(p)
def say(good, got, what):
    print("same" if good else f"got {got}", " ".join(what.split()), sep="\t")
for i, cmd in enumerate(writes + reads):
    a = one(f"edit{i}", cmd); got = a["metrics"]["first_edit_s"]
    say(got == (30 if i < len(writes) else None), got, ("counts: " if i < len(writes) else "does not count: ") + cmd)
got = one("editno", writes[0], "PreToolUse:Bash hook error: use the edit tool", True)["metrics"]["first_edit_s"]; say(got is None, got, "a refused call wrote nothing")
got = one("editfail", writes[0] + "; npm test", "Exit code 1\nFAIL", True)["metrics"]["first_edit_s"]; say(got == 30, got, "a write before a failed test counts")
got = [x["id"] for x in one("editrule", writes[0])["findings"]]; say(got == [], got, "no trigger counts it as an edit")
PY
)
GAP scan >/dev/null; has "$(GAP show edit0)" "first edit after 30 s" "show prints it"

echo "B5: what is a release step; a test script is none"
while IFS=$'\t' read -r r what; do [ "$r" = same ] && ok "$what" || no "$what ($r)"; done < <(PYTHONPATH="$KIT" PYTHONDONTWRITEBYTECODE=1 python3 - 2>&1 <<'PY'
from hiccup_more import releases
for r, cmds in (("y", ("deploy.sh", "scripts/release.sh", "bash scripts/release.sh v1", "make deploy", "my-ship.sh 12", "ops.sh deploy", "ops.sh deploy-prod", "ops.sh merge release/1.2", "ops.sh release/1.2", "latest-release.sh",
                       "contest-deploy.sh", "gh pr merge 7", "agent-forge pr land 7", "test-ship.sh; ops.sh deploy", "cd /srv/x\n# what\x27s next\nops.sh release\necho \x27a\x27")),
                ("n", ("test-ship.sh", "bash ops/test-ship.sh 3", "dev.sh deploy/x-test.sh", "dev.sh deploy.test.sh", "test-deploy.sh", "tests/deploy.sh", "release-test.sh", "ops/deploy-selftest.sh", "# it\x27s\n# ops.sh deploy"))):
    for cmd in cmds:
        print("same" if releases(cmd) == (r == "y") else "the other", f"B5 {r}: " + " ".join(cmd.split()), sep="\t")
PY
)

echo "false hits, the queue wait of a slow call, a failure hidden in a good call (cases: hiccup_runs.py)"
while IFS=$'\t' read -r r what; do [ "$r" = same ] && ok "$what" || no "$what ($r)"; done < <(
  XDG_STATE_HOME="$T/one/state" PYTHONPATH="$KIT:$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 "$KIT/tests/hiccup_runs.py" "$T/one/s.jsonl" 2>&1)
