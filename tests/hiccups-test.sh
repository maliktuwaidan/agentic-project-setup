#!/usr/bin/env bash
# agent-hiccups: every script trigger on synthetic transcripts, hook record, pending order, project filter,
# done and false alarms, thresholds by env, redaction, retention of audited details (temp HOME).
# Usage: bash tests/hiccups-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:?kit dir}" && pwd)"
T=/tmp/hiccups-test
rm -rf /tmp/hiccups-test; mkdir -p "$T/home/.claude" "$T/repo-a/.git" "$T/repo-b/.git"
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state"
unset CLAUDE_CONFIG_DIR
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
has() { if grep -qF -- "$2" <<<"$1"; then ok "$3"; else no "$3 (missing: $2)"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$1"; then no "$3 (found: $2)"; else ok "$3"; fi; }
fired() { grep -qE "^$2 " <<<"$1"; }   # a finding line starts with its trigger id
H=(python3 "$KIT/hiccups.py")

PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 - "$T" <<'EOF'
import json, os, sys, time
from hiccup_fixtures import S, alarms
T = sys.argv[1]; P = os.path.join(T, "home/.claude/projects")
A, B = os.path.join(T, "repo-a"), os.path.join(T, "repo-b")
B0 = time.time() - 7200
s = S("s1", A, B0)
s.prompt("fix the login bug")
s.call("Edit", {"file_path": f"{A}/app.py", "old_string": "a", "new_string": "b"})            # C5: edit as first call
for _ in range(3):                                                                              # A1 A2 C2, C1 cycles
    s.call("Bash", {"command": "npm test"}, "FAIL login.test.js token ghp_abcdefghij123", True)
    s.call("Edit", {"file_path": f"{A}/app.py", "old_string": "b", "new_string": "c"})
s.call("Bash", {"command": "npm test"}, "FAIL again", True)
s.call("Edit", {"file_path": f"{A}/tests/test_app.py", "old_string": "x", "new_string": "y"})  # C3
for _ in range(4):
    s.call("Read", {"file_path": f"{A}/same.md"}, "same text")                                  # A3
for i in range(6):
    s.call("Grep", {"pattern": "x" if i % 2 else "y"}, f"r{i}")                                 # A4
for _ in range(2):
    s.call("Bash", {"command": "foo --bar"}, "bash: foo: command not found", True)             # A5
s.call("Bash", {"command": "cat /root/x"}, "cat: /root/x: Permission denied", True)           # A6
s.say("API Error: 529 overloaded", isApiErrorMessage=True)                                     # A7
s.call("Bash", {"command": "make build"}, "built", wait=130)                                   # A8
for _ in range(3):
    s.call("Bash", {"command": "gh run list --limit 1"}, "queued")                              # A9
s.call("Bash", {"command": "curl https://x.example"}, "curl: (6) Could not resolve host", True)  # A10
s.sys(subtype="stop_hook_summary", hookErrors=["guard failed"], preventedContinuation=True)    # A11
for _ in range(3):
    s.call("Bash", {"command": "python3 x.py"}, "SyntaxError: invalid syntax", True)            # A12
s.sys(subtype="compact_boundary", compactMetadata={"trigger": "auto", "preTokens": 180000})    # B1
s.say("thinking", ctx=200_000)                                                                  # B2, C7 1/3
s.say("still thinking"); s.say("more"); s.say("the answer")                                    # C7 (the last one ends the turn)
s.prompt("[Request interrupted by user]")                                                      # D1
s.rec({"type": "attachment", "attachment": {"type": "queued_command", "prompt": "no, I said use the other file"}})  # D2, queued
s.call("Bash", {"command": "git revert HEAD --no-edit"})                                       # D3
s.call("Edit", {"file_path": f"{A}/app.py", "old_string": "c", "new_string": "d"})            # C6: no check after
s.t += 30_000; s.call("Bash", {"command": "make x"}, "Exit code 2\nboom", True)                 # A1 time skips the idle night
s.save(f"{P}/-a/s1.jsonl")
f = S("s6", A, B0)                                                                              # fork of s1: shared prefix not counted again
f.lines = [dict(x, sessionId="s6") for x in s.lines]
f.lines.insert(0, {"type": "derived-from", "sessionId": "s6", "sessions": [{"id": "s1", "via": "fork"}]})
f.t = s.t; f.prompt("next"); f.say("done")
f.save(f"{P}/-a/s6.jsonl")
q = S("s5", A, B0 + 4000)                                                                       # false alarms of the 2026-12-16 audit
q.prompt("find it")
for p in ("foo", "bar", "baz"):                                                                 # A1: grep with no match
    q.call("Bash", {"command": f"grep -c {p} x.txt"}, "Exit code 1\n0", True)
q.call("Bash", {"command": "rg qux"}, "Exit code 1", True)
q.call("AskUserQuestion", {"questions": []}, "a", wait=600)                                     # A8: owner waits
q.call("mcp__terminal__run_in_terminal", {"command": "sudo x"}, "done", wait=300)
for _ in range(3):                                                                              # A9: background runs, woken by a notice
    q.call("Bash", {"command": "sleep 60; gh run view 1", "run_in_background": True}, "started")
for _ in range(3):
    q.prompt("<task-notification><summary>build still broken</summary></task-notification>")    # D2: not the owner
    q.say("noted, still waiting", ctx=90_000)                                                   # C7: turn-ending answers
q.say("summary", ctx=160_000)                                                                   # B2: 70k growth over a 90k start
q.save(f"{P}/-a/s5.jsonl")
for k, t0 in (("1", B0 + 4000), ("2", B0 + 6000)):                                              # E1: one agent after the other
    g = S("s5", A, t0); g.call("Edit", {"file_path": f"{A}/notes.md", "old_string": "a", "new_string": "b"})
    g.save(f"{P}/-a/s5/subagents/agent-{k}.jsonl")
alarms(P, A, B0)
n = S("s7", A, B0 + 5000)                                                                       # triggers added from the 2026-12-16 audit
n.prompt("ship the fix")
n.say("starting", ctx=70_000)                                                                   # B3: startup context over 60k
n.call("Bash", {"command": "./build.sh 2>&1 | tail -3"}, "Error: cannot find module x")         # A13: error text, exit 0
n.call("Bash", {"command": "pytest -q | tail -2"}, "FAILED tests/test_a.py::t - assert 1 == 2")  # A13
n.call("Bash", {"command": "grep -n error app.log | head"}, "12: error: old")                   # A13: a search for errors is not one
n.call("Bash", {"command": "gh pr checks 69 --watch >/dev/null 2>&1 && gh pr merge 69 --squash"}, "merged")   # A14: && stops on red checks, no hit
n.call("Bash", {"command": "gh pr merge 70 --squash"}, "merged")                                                 # A14: no checks wait, no hit
n.call("Bash", {"command": "gh pr checks 69 --watch; echo rc=$?; gh pr merge 69 --squash"}, "merged")           # A14: merge runs after red checks
n.call("Bash", {"command": "agent-forge pr checks 5 || agent-forge pr land 5"}, "landed")                       # A14: || runs it on failure
n.call("Bash", {"command": "gh pr checks 71 --watch\ngh pr merge 71 --squash"}, "merged")                       # A14: a newline runs it too
n.say("Correction: I was wrong about the count, it is 4.")                                     # C11: self-retraction
n.call("Bash", {"command": "gh pr create --title a"}); n.call("Bash", {"command": "gh pr create --title b"})  # C12: 2 PRs, 1 request
for _ in range(3):                                                                              # C13: 3 review rounds on PR 12
    n.call("Agent", {"subagent_type": "pr-reviewer", "description": "review", "prompt": "Review PR 12"})
n.call("Agent", {"subagent_type": "reviewer", "description": "review task 1", "prompt": "check it"})  # no PR number: no round
n.prompt("make it concise")                                                                    # D2: short correction
n.save(f"{P}/-a/s7.jsonl")
for k in ("1", "2"):                                                                            # E4: agents fail on the same first error
    g = S("s7", A, B0 + 5000); g.call("Bash", {"command": f"run {k}"}, "Exit code 1\nmodule foo not found", True)
    g.save(f"{P}/-a/s7/subagents/agent-{k}.jsonl")
for k, agent_calls in (("1", 41), ("2", 2)):                                                    # C8, E1
    g = S("s1", A, B0)
    g.call("Edit", {"file_path": f"{A}/shared.py", "old_string": "0", "new_string": "a"})
    for _ in range(agent_calls - 2):
        g.call("Read", {"file_path": f"{A}/r{_}.py"})
    g.call("Edit", {"file_path": f"{A}/shared.py", "old_string": "a", "new_string": "b"})
    g.save(f"{P}/-a/s1/subagents/agent-{k}.jsonl")
c = S("s2", A, B0 + 3000)
c.prompt("add a note"); c.call("Read", {"file_path": f"{A}/app.py", "offset": 1, "limit": 20})
c.call("Read", {"file_path": f"{A}/b.py"}); c.call("Read", {"file_path": f"{A}/c.py"})
c.call("Edit", {"file_path": f"{A}/app.py", "old_string": "d", "new_string": "e"}); c.call("Bash", {"command": "pytest -q"}, "3 passed")
for _ in range(4):   # agent-cpu-gate holds are intended and sent again by design: no A1, A2 or A3, s2 stays clean
    c.call("Agent", {"prompt": "p"}, "CPU gate: waited 600 s in the queue, the server is still over a limit. CPU 90% (limit 60%), memory 10% (limit 70%).", True)
for _ in range(4):   # identical task-list advances are by design: no A3
    c.call("mcp__ccd_turn__update_plan", {"advance": True}, "Plan updated.")
# host notices, not agent errors: no A1, A2 or A11
c.call("mcp__ccd_turn__update_plan", {"advance": True}, "PreToolUse:mcp__ccd_turn__update_plan hook error: Not shown: you are a subagent, and the app shows only the main conversation's task list and wrap-up.", True)
for _ in range(2):
    c.call("Bash", {"command": "ls"}, "PreToolUse hook did not respond before its timeout (host client may be unreachable). The tool call was not executed.", True)
c.save(f"{P}/-a/s2.jsonl")
for sid, cmd, rc in (("g1", "grep -n foo x", 1), ("g2", "grep -n foo x", 2), ("g3", "pytest -q", 1)):   # exit 1 of grep/diff is no failure
    g = S(sid, A, B0 + 4000); g.prompt("look")
    for i in range(3):   # distinct commands: no A9 poll hit on the shared trigger counts
        g.call("Bash", {"command": f"{cmd} {i}"}, f"Exit code {rc}\nout", True)
    g.save(f"{P}/-a/{sid}.jsonl")
o = S("s3", B, B0); o.prompt("hi"); o.say("hello"); o.save(f"{P}/-b/s3.jsonl")
o = S("p1", T, B0); o.prompt("hi"); o.say("hello"); o.save(f"{P}/-parent/p1.jsonl")   # parent folder of repo-a and repo-b
o = S("s4", A, B0); o.prompt("open"); o.say("still running"); o.save(f"{P}/-a/s4.jsonl", age=10)  # open: not pending yet
for sid, res, err in (("hold1", "PreToolUse:Bash hook error: CPU gate: waited 600 s in the queue, the server is still over a limit.", True),
                      ("hold2", "built", False)):   # A8: a call the CPU gate held, then refused, never ran
    v = S(sid, A, B0 + 4000); v.prompt("build it"); v.call("Bash", {"command": "make slow"}, res, err, wait=600); v.save(f"{P}/-a/{sid}.jsonl")
v = S("raw1", A, B0 + 4000); v.prompt("push it")   # evidence numbers: a blank and an unparsable line come before the flagged record
v.call("Bash", {"command": "git push -f"}, "PreToolUse:Bash hook denied: no force push", True); v.save(f"{P}/-a/raw1.jsonl")
raw = open(f"{P}/-a/raw1.jsonl").read().split("\n"); raw[1:1] = ["", "{not json"]
open(f"{P}/-a/raw1.jsonl", "w").write("\n".join(raw)); os.utime(f"{P}/-a/raw1.jsonl", (time.time() - 3600, time.time() - 3600))
for i in range(10):
    r = S(f"r{i}", B, B0 - 50_000 + i * 100); r.prompt("x"); r.say("y"); r.save(f"{P}/-b/r{i}.jsonl")
EOF

echo "hook record"
printf '{"session_id":"s1","hook_event_name":"Notification","notification_type":"permission_prompt","message":"x"}' | "${H[@]}" record
printf '{"session_id":"s1","hook_event_name":"StopFailure","error":"rate_limit"}' | "${H[@]}" record
printf 'not json' | "${H[@]}" record; rc=$?
[ "$rc" = 0 ] && ok "record: bad input exits 0" || no "record: bad input rc $rc"
[ "$(wc -l < "$XDG_STATE_HOME/agent-stack/hiccups/live/s1.jsonl")" = 2 ] && ok "record: 2 events kept" || no "record: live file"

echo "scan and show"
out="$("${H[@]}" scan 2>&1)"; has "$out" "flagged" "scan summary"
s1="$("${H[@]}" show s1 2>&1)"
for id in A1 A2 A3 A4 A5 A6 A7 A8 A9 A10 A11 A12 B1 B2 C1 C2 C3 C5 C6 C7 C8 D1 D2 D3 D8 E1; do
  if fired "$s1" "$id"; then ok "trigger $id fires"; else no "trigger $id fires"; fi
done
has "$s1" "[redacted]" "secret redacted in evidence"
hasnt "$s1" "ghp_abcdefghij123" "token not stored"
has "$s1" "rate_limit" "StopFailure hook event used"
has "$s1" "main:" "evidence points to transcript lines"
s2="$("${H[@]}" show s2 2>&1)"
has "$s2" "no trigger fired" "clean session: no finding"
grep -qE '^[A-E][0-9]+ ' <<<"$s2" && no "clean session has a finding line" || ok "clean session has no finding line"
a1s="$(grep -E '^A1 ' <<<"$s1" | sed -E 's/.* time ([0-9]+) s.*/\1/')"
[ "${a1s:-99999}" -lt 3600 ] && ok "A1 time leaves out idle gaps" || no "A1 time leaves out idle gaps: $a1s s"
s5="$("${H[@]}" show s5 2>&1)"
for id in A1 A8 A9 B2 C7 D2 E1; do
  if fired "$s5" "$id"; then no "false alarm $id stays quiet"; else ok "false alarm $id stays quiet"; fi
done
s8="$("${H[@]}" show s8 2>&1)"; s9="$("${H[@]}" show s9 2>&1)"
for id in A11 D2 C3 E1; do
  if fired "$s8" "$id"; then no "false alarm $id stays quiet (2026-12-18)"; else ok "false alarm $id stays quiet (2026-12-18)"; fi
done
for id in A11 D2; do
  if fired "$s9" "$id"; then ok "real $id still fires"; else no "real $id still fires"; fi
done
hasnt "$("${H[@]}" pending 2>&1)" "probe1" "a scratchpad probe session is not scanned"
g1="$("${H[@]}" show g1 2>&1)"; g2="$("${H[@]}" show g2 2>&1)"; g3="$("${H[@]}" show g3 2>&1)"
if fired "$g1" A1 || fired "$g1" C2; then no "grep exit 1 is no A1 or C2"; else ok "grep exit 1 is no A1 or C2"; fi
if fired "$g2" A1; then ok "grep exit 2 still A1"; else no "grep exit 2 still A1"; fi
if fired "$g3" C2; then ok "pytest exit 1 still C2"; else no "pytest exit 1 still C2"; fi
if fired "$("${H[@]}" show hold1 2>&1)" A8; then no "a CPU gate queue hold is no A8"; else ok "a CPU gate queue hold is no A8"; fi
if fired "$("${H[@]}" show hold2 2>&1)" A8; then ok "a 600 s run is still A8"; else no "a 600 s run is still A8"; fi
f12="$T/home/.claude/projects/-a/raw1.jsonl"; n12="$(grep -n 'no force push' "$f12" | cut -d: -f1)"
ev12="$("${H[@]}" show raw1 2>&1 | grep -A1 '^A11 ' | tail -1)"
has "$ev12" "main:$n12 " "evidence number is the raw line of the record holding its text (line $n12)"
grep -qF 'no force push' <<<"$(sed -n "${n12}p" "$f12")" && ok "sed -n Np shows the evidence record" || no "sed -n Np shows the evidence record"
s6="$("${H[@]}" show s6 2>&1)"
has "$s6" "no trigger fired" "fork: shared prefix not counted again"
s7="$("${H[@]}" show s7 2>&1)"
for id in A13 A14 B3 C11 C12 C13 D2 E4; do
  if fired "$s7" "$id"; then ok "trigger $id fires"; else no "trigger $id fires"; fi
done
grep -qE '^A13 .* x2 ' <<<"$s7" && ok "A13: a search for errors does not count" || no "A13 count: $(grep '^A13' <<<"$s7")"
grep -qE '^A14 .* x3 ' <<<"$s7" && ok "A14: only a ;, newline or || before the merge counts" || no "A14 count: $(grep '^A14' <<<"$s7")"
grep -qE '^C13 .* x3 ' <<<"$s7" && ok "C13: a review with no PR number is no round" || no "C13 count: $(grep '^C13' <<<"$s7")"
for s in "$s1" "$s5"; do grep -qE '^(A13|A14|B3|C11|C12|C13|E4) ' <<<"$s" && no "new triggers quiet in s1, s5" || ok "new triggers quiet in s1, s5"; done

echo "pending"
p="$("${H[@]}" pending 2>&1)"
[ "$(head -1 <<<"$p" | awk '{print $1}')" = s1 ] && ok "flagged session listed first" || no "pending order: $(head -1 <<<"$p")"
has "$p" "s2" "not-audited clean session is pending too"
hasnt "$p" "s4" "open session (changed < 10 min ago) waits"
pa="$("${H[@]}" pending --project "$T/repo-a")"; hasnt "$pa" "s3" "project filter"
hasnt "$pa" "p1" "a parent-folder session is not pending for a child repo"
[ "$("${H[@]}" pending --project "$T/repo-b" --count)" = 11 ] && ok "count for repo-b" || no "count repo-b: $("${H[@]}" pending --project "$T/repo-b" --count)"

echo "done, false alarms, triggers"
"${H[@]}" "done" s1 --fp A9,ZZ >/dev/null
pa2="$("${H[@]}" pending --project "$T/repo-a")"; hasnt "$pa2" "s1" "done removes from pending"
tr="$("${H[@]}" triggers)"
grep -qE '^A9 +3 +G +1 +1 ' <<<"$tr" && ok "triggers: A9 hit 1, false alarm 1" || no "triggers A9: $(grep '^A9' <<<"$tr")"
"${H[@]}" "done" nope >/dev/null; [ $? = 1 ] && ok "unknown session: rc 1" || no "unknown session rc"
# a session from a removed worktree is indexed under two slugs: done marks both
d="$XDG_STATE_HOME/agent-stack/hiccups/wt-gone-000000"; mkdir -p "$d"
printf '{"s2": {"mtime": 0, "end": 0, "ids": ["A1"], "audited": false, "fp": [], "repo": "%s"}}' "$T/repo-a" > "$d/index.json"
"${H[@]}" "done" s2 >/dev/null
hasnt "$("${H[@]}" pending)" "s2" "done marks a session indexed under two slugs"
python3 - "$XDG_STATE_HOME/agent-stack/hiccups" <<'EOF'
import glob, json, sys
S = sys.argv[1]
row = next(i["s1"] for p in glob.glob(S + "/repo-a-*/index.json") for i in [json.load(open(p))] if "s1" in i)
p = S + "/wt-gone-000000/index.json"; d = json.load(open(p)); d["s1"] = row; json.dump(d, open(p, "w"))
EOF
tr2="$("${H[@]}" triggers)"
grep -qE '^A9 +3 +G +1 +1 ' <<<"$tr2" && ok "triggers: a session under two slugs counts once" || no "triggers twice: $(grep '^A9' <<<"$tr2")"

echo "thresholds by env and rescan"
touch "$T/home/.claude/projects/-a/s1.jsonl"
AGENT_HICCUP_A1=0 "${H[@]}" scan >/dev/null
if fired "$("${H[@]}" show s1)" A1; then no "AGENT_HICCUP_A1=0 turns A1 off"; else ok "AGENT_HICCUP_A1=0 turns A1 off"; fi
fired "$("${H[@]}" show s1)" A10 && ok "A10 still fires" || no "A10 still fires"
grep -q s1 <<<"$("${H[@]}" pending --project "$T/repo-a")" && no "rescan keeps audited flag" || ok "rescan keeps audited flag"

echo "retention"
for i in 0 1 2 3 4 5 6 7 8 9; do "${H[@]}" "done" "r$i" >/dev/null; done
"${H[@]}" scan >/dev/null
n="$(ls "$XDG_STATE_HOME"/agent-stack/hiccups/repo-b-*/r*.json 2>/dev/null | wc -l)"
[ "$n" = 8 ] && ok "audited details: newest 8 kept" || no "audited details kept: $n"
r0="$("${H[@]}" show r0)"; grep -q "no details" <<<"$r0" && ok "pruned detail says so" || no "pruned detail message"

echo "hiccups-test: $pass passed, $fail failed"
[ "$fail" = 0 ]
