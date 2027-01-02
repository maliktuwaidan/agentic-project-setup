# agent-hiccups said: what the owner typed, answered and allowed in one session. Sourced by hiccups-test.sh (its ok, no, has, hasnt, H, T).
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys, time; from hiccup_fixtures import said; said(sys.argv[1], "/tmp/repo-x", time.time() - 3600)' "$T/said/projects"
sd() { CLAUDE_CONFIG_DIR="$T/said" "${H[@]}" said "$@"; }
o="$(sd e5a1)"
has "$o" "rename the widget helper" "said: plain typed prompt"
has "$o" "move the cache to disk" "said: prompt behind a status note"
hasnt "$o" "status note words" "said: status note left out"
hasnt "$o" "only app words" "said: app-only message left out"
hasnt "$o" "background job" "said: task notification left out"
has "$o" "Store: Disk" "said: question answer"
has "$o" "make tidy" "said: owner grant"
hasnt "$o" "make quiet" "said: grant by mode left out"
[ "$(grep -cE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} ' <<<"$o")" = 4 ] && ok "said: 4 items, each with a time" || no "said: items with a time: $o"
[ "$(grep -n 'rename' <<<"$o" | cut -d: -f1)" -lt "$(grep -n 'Disk' <<<"$o" | cut -d: -f1)" ] && ok "said: oldest first" || no "said: order"
[[ "$o$(sd e5a1 --full)" != *[$'\e\a']* ]] && ok "said: no terminal escape in a title or a prompt" || no "said: terminal escape printed"
hasnt "$o" "last word" "said: a long prompt is cut"
has "$(sd e5a1 --full)" "last word" "said --full: the whole prompt"
[ "$(sd widget CACHE)" = "$o" ] && ok "said: title words find the session" || no "said: title words"
sd zebra >/dev/null; [ $? = 1 ] && ok "said: unknown word exits 1" || no "said: unknown word exit"

echo "C2 from a failed background run, nothing from a call with no verdict"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys, time; from hiccup_runs import runs; runs(sys.argv[1], "/tmp/repo-x", time.time() - 3600, sys.argv[2])' \
  "$T/home/.claude/projects" "$XDG_STATE_HOME/agent-stack/hiccups/live"
printf '{"session_id":"ev1","hook_event_name":"PermissionDenied","tool_name":"Bash","tool_use_id":"toolu_1"}' | "${H[@]}" record
has "$(cat "$XDG_STATE_HOME/agent-stack/hiccups/live/ev1.jsonl")" '"tool_use_id": "toolu_1"' "record: a denial keeps its call id"
"${H[@]}" scan >/dev/null 2>&1
for c in "bg1 y C2 failed-run-notice" "bg2 y C2 queued-failed-run-notice" "bg3 n C2 completed-run" "bg4 n C2 typed-quote" "bg5 n C2 agent-result-quote" \
         "unj1 n A1 no-verdict" "unj1 n C1 no-verdict" "unj1 n C2 no-verdict" "unj1 n C3 no-verdict" "unj1 n C4 no-verdict" "unj1 n C5 no-verdict" "unj1 n C6 no-verdict" \
         "unj2 y A1 real-failures-beside" "unj2 y C2 real-failures-beside" \
         "den1 y A6 denial-beside-no-verdict" "den2 y A6 the-denied-call's-id" "den3 n A6 the-unjudged-call's-id" "den4 n A6 lone-no-verdict"; do set -- $c
  fired "$("${H[@]}" show "$1" 2>&1)" "$3" && r=y || r=n; [ "$r" = "$2" ] && ok "$3 $4: $2" || no "$3 $4: want $2, got $r"
done

echo "A8 from the command's own start, a hook A6 inside A1, B5 release over 300k"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys, time; from hiccup_fixtures import timing; timing(sys.argv[1], sys.argv[2], time.time() - 3600, sys.argv[3])' \
  "$T/home/.claude/projects" "$T/repo-a" "$XDG_STATE_HOME/agent-stack/hiccups/live"
"${H[@]}" scan >/dev/null 2>&1
for c in "t8a n A8 classifier-denial" "t8b n A8 queue-hold" "t8c n A8 verdict-wait-then-5s" "t8d y A8 130s-from-start" "da1 y A1 three-errors" "da1 n A6 denials-already-in-A1" \
         "perm1 n A8 permission-wait" "perm1 y D8 permission-wait" "perm2 y A8 idle-notice-only" "perm3 y A8 130s-after-the-prompt" "dup1 n A9 call-stored-twice" \
         "da2 y A6 lone-denial" "rel1 y B5 merge-at-350k" "rel5 y B5 push-main-at-333k" "rel6 y B5 make-deploy-at-424k" "rel2 n B5 merge-at-250k" \
         "rel3 n B5 read-only-at-350k" "rel4 n B5 subagent-at-350k" "rel7 n B5 feature-branch-push" \
         "nam1 n B5 read-a-deploy-file" "nam2 n B5 python-edits-a-deploy-file" "nam3 n B5 quoted-or-syntax-check" "shp1 y B5 ship-script-after-cd" "shp2 y B5 bash-ship-script" \
         "shp3 y B5 deploy-over-ssh" "shp4 n B5 ship-at-250k" "img1 n A3 same-path-new-image" "img2 y A3 same-image-4-times"; do set -- $c
  fired "$("${H[@]}" show "$1" 2>&1)" "$3" && r=y || r=n; [ "$r" = "$2" ] && ok "$3 $4: $2" || no "$3 $4: want $2, got $r"
done

echo "cost of a refusal and of an owner wait, refused checks"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys, time; from hiccup_fixtures import costs; costs(sys.argv[1], sys.argv[2], int(time.time()) - 9000, sys.argv[3])' \
  "$T/home/.claude/projects" "$T/repo-a" "$XDG_STATE_HOME/agent-stack/hiccups/live"
"${H[@]}" scan >/dev/null 2>&1
while IFS='|' read -r sid want what; do has "$("${H[@]}" show "$sid" 2>&1)" "$want" "$sid $what"; done <<'EOF'
blk1|x2 [G] time 40 s, tokens 40020 |A11: two far refusals do not span the gap
blk2|x2 [G] time 40 s, tokens 40020 |A11: two close refusals count once
blk3|x1 [G] time 20 s, tokens 60030 |A11: no good call after it, to the last record, idle left out
blk4|x1 [G] time 10 s, tokens 20010 |A11: an agent's refusal counts in its own thread
own1|x1 [GP] time 2000 s, tokens 20010 |D8: seconds and tokens of a long card
own1|permission_prompt 2000 s Bash|D8: text of a long card names its tool
own2|x1 [GP] time 0 s|D8: an idle notice has no seconds
own2|idle_prompt 2004 s|D8: an idle notice counts to the next record
own3|x2 [GP] time 900 s, tokens 40020 |D8: two cards, without the work between them
own3|permission_prompt 500 s|D8: a card ends where the command starts
own4|permission_prompt 500 s|D8: the agent's call, not the Agent call around it
own5|permission_prompt 500 s Read|D8: the waiting call, not the one already running
own6|x1 [GP] time 0 s|D8: only a running call, no card to measure
own7|permission_prompt 498 s Bash|D8: near-equal call times, the first to end
EOF
echo "A8 of calls sent in one message, cost per thread, show by prefix and --around"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 - "$T/home/.claude/projects/-a" "$T/repo-a" "$XDG_STATE_HOME/agent-stack/hiccups/live" <<'EOF'
import json, sys, time
from hiccup_fixtures import S
P, A, live = sys.argv[1:]; B0 = int(time.time()) - 9000
def batch(sid, sent, came):   # sent: (id, tool) in one message; came: (id, seconds after the record before, call-started?)
    v = S(sid, A, B0); v.prompt("build it")
    for i, name in sent:
        v.rec({"type": "assistant", "message": {"id": "m", "content": [{"type": "tool_use", "id": i, "name": name, "input": {"command": "make " + i}}]}}, 0)
    for i, dt, started in came:
        v.rec({"type": "call-started", "toolUseId": i} if started else {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": i, "content": "ok"}]}}, dt)
    v.save(f"{P}/{sid}.jsonl")
two = [("a", "Bash"), ("b", "Bash")]
batch("bat1", two, [("a", 130, 0), ("b", 10, 0)])
batch("bat2", two, [("a", 60, 0), ("b", 130, 0)])
batch("bat3", two, [("b", 5, 0), ("a", 130, 0)])
batch("bat4", two, [("a", 60, 0), ("b", 40, 1), ("b", 125, 0)])
batch("bat5", two, [("a", 130, 0), ("b", 0, 0)])
batch("bat6", two, [("a", 0, 1), ("b", 0, 1), ("a", 100, 0), ("b", 100, 0)])
batch("agt1", [("a", "Agent"), ("t", "Task"), ("w", "Workflow")], [("a", 900, 0), ("t", 900, 0), ("w", 900, 0)])
bad = lambda v, k, ctx=20_000: v.call("Bash", {"command": f"step {k}"}, f"boom {k}", True, ctx=ctx)
v = S("cst1", A, B0); v.prompt("tidy up")   # main and an agent work at the same time, each has 3 errors
for k in "abc":
    bad(v, k)
for k in "de":
    v.call("Bash", {"command": f"git revert {k}"})
v.save(f"{P}/cst1.jsonl")
g = S("cst1", A, B0 + 5)
for k in "xyzuvw":
    bad(g, k, 30_000) if k in "xyz" else g.call("Read", {"file_path": k}, k, ctx=30_000)
g.save(f"{P}/cst1/subagents/agent-a.jsonl")
open(f"{live}/cst1.jsonl", "w").write(json.dumps({"hook_event_name": "StopFailure", "error": "overloaded", "ts": B0 + 15}) + "\n")   # the time of an agent's message
S("cst2", A, B0).save(f"{P}/cst2.jsonl")
for k, t in ("a", 0), ("b", 300):   # E4: the same first error at two times, more calls between them
    g = S("cst2", A, B0 + t); g.call("Bash", {"command": "run"}, "Exit code 1\nmodule foo not found", True)
    for i in range(9):
        g.call("Read", {"file_path": f"{k}{i}"}, f"{k}{i}")
    g.save(f"{P}/cst2/subagents/agent-{k}.jsonl")
for sid in ("wide1", "wide12"):
    v = S(sid, A, B0); v.prompt("hi"); v.save(f"{P}/{sid}.jsonl")
def steps(v, path):   # steps 5 to 7 fail: their windows overlap
    for k in range(1, 11):
        v.rec({"type": "file-history-snapshot"}, 0)
        bad(v, f"{k} token ghp_abcdefghij123 " + "z" * 900) if k in (5, 6, 7) else v.call("Bash", {"command": f"step {k}"}, f"fine {k}")
    v.save(path)
v = S("ctx1", A, B0); v.prompt("start here"); steps(v, f"{P}/ctx1.jsonl")
S("ctx2", A, B0).save(f"{P}/ctx2.jsonl"); steps(S("ctx2", A, B0), f"{P}/ctx2/subagents/agent-a.jsonl")
v = S("ctx3", A, B0)
for i in range(200):
    v.call("Bash", {"command": f"step {i} " + "y" * 400}, f"{i} " + "z" * 400, i % 25 == 24, wait=1)
for k in "de":   # a second finding, after the windows of the first
    v.call("Bash", {"command": f"git revert {k}"})
v.save(f"{P}/ctx3.jsonl")
v = S("esc1", A, B0); v.prompt("hi")   # OSC 52 writes the clipboard, CSI 2J clears the screen, U+202E turns the text around
v.call("Bash", {"command": "cat a"}, "ok \x1b]52;c;aGVsbG8=\x07 near")
for k in "abc":
    v.call("Bash", {"command": f"step {k}"}, f"caf\u00e9 {k} \x1b]52;c;aGVsbG8=\x07\x1b[2J\x9b2J\u202e end g\x1bhp_abcdefghij123", True)
v.save(f"{P}/esc1.jsonl")
EOF
"${H[@]}" scan >/dev/null 2>&1
while IFS='|' read -r sid want what; do has "$("${H[@]}" show "$sid" 2>&1)" "$want" "$sid $what"; done <<'EOF'
bat1|A8 slow command (120 s+) x1 |A8: a quick call behind a slow one is not slow
bat2|  130 s make b|A8: the clock starts at the result before
bat3|  130 s make a|A8: results in another order
bat4|  125 s make b|A8: its own start, later than the result before
bat5|A8 slow command (120 s+) x1 |A8: two results at one time count once
bat6|  200 s make b|A8: its own start wins over a result that came while it ran
cst1|A1 tool errors x3 [GP] time 40 s, tokens 60030 |cost: main only
cst1|A1 tool errors x3 [GP] time 40 s, tokens 90030 |cost: the agent only
cst1|D3 undo or revert x2 [GP] time 20 s, tokens 40020 |cost: a D finding is main only
cst1|A7 API error or rate limit x1 [G] time 0 s, tokens 0 hook|cost: a hook finding is main only
cst2|E4 agents fail on one first error x2 [G] time 40 s, tokens 40020 |cost: each agent from its failure to its next good call
agt|session agt1 |show: a unique prefix
wide1|session wide1 |show: an exact id wins over a prefix
EOF
fired "$("${H[@]}" show agt1 2>&1)" A8 && no "A8: waiting for an agent is no slow command" || ok "A8: waiting for an agent is no slow command"
o="$("${H[@]}" show wide)"; r=$?; [ "$r" = 1 ] && has "$o" "wide12" "show: several matches are listed, exit 1" || no "show: several matches: exit $r, $o"
for p in nope ""; do o="$("${H[@]}" show "$p")"; r=$?; [ "$r" = 1 ] && has "$o" "no details for" "show: no match for '$p'" || no "show: no match for '$p': exit $r"; done
win() { grep -cE '^ +>?[0-9]+  [0-9]{4}-' <<<"$1"; }
o="$("${H[@]}" show ctx1 --around 1 2>&1)"
[ "$(win "$o")" = 7 ] && ok "around: overlapping windows are merged" || no "around: want 7 records, got $(win "$o")"
has "$o" "Bash: step 8" "around: the record after"; hasnt "$o" "fine 8" "around: no more than N"
[ "$(grep -cE '^ +>[0-9]+ .*Bash error: boom' <<<"$o")" = 3 ] && ok "around: the evidence records are marked" || no "around: marks: $o"
hasnt "$o" "ghp_" "around: a token is masked"
[ "$(awk '{ if (length($0) > m) m = length($0) } END { print m }' <<<"$o")" -lt 400 ] && ok "around: long records are cut" || no "around: a line over 400"
n="$(sed -nE 's/^ +>([0-9]+) .*boom 6 .*/\1/p' <<<"$o")"
grep -q "boom 6" <<<"$(sed -n "${n:-1}p" "$T/home/.claude/projects/-a/ctx1.jsonl")" && ok "around: line numbers of the file" || no "around: line number $n"
o="$("${H[@]}" show --around 1 ctx2 2>&1)"; [ "$(win "$o")" = 7 ] && ok "around: records of a subagent file" || no "around: subagent: $(win "$o")"
[ "$(win "$("${H[@]}" show ctx1 --around 2>&1)")" = 11 ] && ok "around: 3 records by default" || no "around: default"
o="$("${H[@]}" show ctx3 --around 20 2>&1)"; [ "${#o}" -gt 30000 ] && [ "${#o}" -lt 41000 ] && has "$o" "cut at 40" "around: a long output is cut and says so" || no "around: size ${#o}"
[ "$(grep -c "cut at 40" <<<"$o")" = 1 ] && ok "around: the cut is said once" || no "around: the cut is said once"
p="$("${H[@]}" show ctx3)"; has "$p" "D3 undo" "around: the long session has a second finding"
l="$(grep -vxFf <(echo "$o") <<<"$p")"; [ -z "$l" ] && ok "around: the cut keeps every finding and evidence line" || no "around: lost in the cut: $l"
o="$("${H[@]}" show esc1 --around 2>&1)"; has "$o" "café a ]52;c;aGVsbG8=[2J2J end" "clean: accents stay, escapes lose their control characters"
[ "$(win "$o")" -gt 3 ] && ! LC_ALL=C.UTF-8 grep -qP '[\x00-\x08\x0b-\x1f\x7f\x{80}-\x{9f}\x{202a}-\x{202e}]' <<<"$o" && ok "clean: no control or bidi character in show --around" || no "clean: control character in: $(cat -v <<<"$o")"
hasnt "$o" "hp_abc" "clean: a token split by a control character is masked"
hasnt "$o" "changed after the scan" "around: no warning for an unchanged transcript"
touch "$T/home/.claude/projects/-a/esc1.jsonl"; o="$("${H[@]}" show esc1 --around 2>&1)"
[ "$(grep -c "changed after the scan" <<<"$o")" = 1 ] && ok "around: a transcript changed after the scan: one warning" || no "around: no warning for a changed transcript"
o="$("${H[@]}" show perm1 --around 2>&1)"; [ "$o" = "$("${H[@]}" show perm1)" ] && ok "around: no window for a hook event" || no "around: hook: $o"
for n in 0 21; do "${H[@]}" show ctx1 --around $n >/dev/null 2>&1; [ $? = 2 ] && ok "around: $n is refused" || no "around: $n"; done
rm "$T/home/.claude/projects/-a/ctx1.jsonl"; has "$("${H[@]}" show ctx1 --around 2>&1)" "not in the transcript" "around: a deleted transcript says so"

echo "a rule change analyses unchanged sessions again, an audited one stays audited"
idx() { python3 - "$XDG_STATE_HOME/agent-stack/hiccups" "$@" <<'EOF'
import glob, json, sys
root, what, *sids = sys.argv[1:]
for p in glob.glob(root + "/*/index.json"):
    d = json.load(open(p))
    for sid in sids:
        r = d.get(sid)
        if r and what == "get":
            print(sid, r["ids"], r["audited"], r.get("audited_on"), r.get("audited_end") == r["end"], r["mtime"], r["fp"])
        elif r:   # as a kit with other rules left it; "same": this kit's own row
            r["ids"] = ["Z9"]; r.update({"old": {"rules": 0}}.get(what, {}))
            what == "none" and r.pop("rules", None); r["audited"] and r.update(audited_on="2026-01-02")
    json.dump(d, open(p, "w"))
EOF
}
"${H[@]}" done blk1 --fp A9 >/dev/null; idx same blk2; a="$(idx get blk1 | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2}/2026-01-02/')"; idx none blk1; idx old blk3
"${H[@]}" scan >/dev/null 2>&1
[ "$(idx get blk1)" = "$a" ] && has "$a" "True 2026-01-02 True" "rules: audited row analysed again, its audit kept" || no "rules: audited row: want $a, got $(idx get blk1)"
has "$(idx get blk3)" "['A11'] False" "rules: another version is analysed again"
has "$(idx get blk2)" "['Z9'] False" "rules: the same version is not analysed again"
o="$("${H[@]}" pending --json)"; hasnt "$o" '"blk1"' "rules: an audited session is not pending again"
for c in "ref1 n C2" "ref1 n C3" "ref1 n C5" "ref1 y C6" "ref1 y A11" "ref2 y C2" "ref2 y C3" "ref2 y C5" "ref2 n C6"; do set -- $c
  fired "$("${H[@]}" show "$1" 2>&1)" "$3" && r=y || r=n; [ "$r" = "$2" ] && ok "$3 $1 refused or failed checks: $2" || no "$3 $1 refused or failed checks: want $2, got $r"
done
for p in 'sudo + " -u" * 200 + " ls;"' 'sudo + " -u x" * 200 + " ls"' 'sudo + " -n" * 200 + " ls"' '"a run -- " * 200 + "ls"' '"A=1 " * 200 + "ls"' '"timeout 5 " * 200 + "ls"' '"git push " * 200 + "x"'; do
  t="$(cd "$KIT" && PYTHONPATH="$KIT" PYTHONDONTWRITEBYTECODE=1 timeout 5 python3 -c "
import time; from hiccup_more import releases
sudo = 'sudo'; s = time.time(); r = releases($p); print('fast' if not r and time.time() - s < 0.1 else 'slow')")"
  [ "$t" = fast ] && ok "B5 under 0.1 s: $p" || no "B5 slow: $p"
done
echo "a done while a scan runs is kept, a session that goes on after it is pending again"
idx none blk2 blk4
# from the kit folder: python looks in the current folder first, which can be another checkout
(cd "$KIT" && PYTHONPATH="$KIT" PYTHONDONTWRITEBYTECODE=1 python3 -) >/dev/null 2>&1 <<'EOF'
import hiccups
real, n = hiccups.hr.analyse, []
def analyse(*a):   # the `done` comes at the second analysis: the index is loaded, not yet written
    n.append(1)
    len(n) == 2 and hiccups.done(["blk2"], [])
    return real(*a)
hiccups.hr.analyse = analyse
hiccups.scan(0, None)
EOF
has "$(idx get blk2)" "] True " "done during a scan: still audited"
python3 - "$T/home/.claude/projects/-a/blk2.jsonl" <<'EOF'
import datetime, json, os, sys, time
p, t = sys.argv[1], time.time() - 3000
d = json.loads(open(p).read().splitlines()[-1])
d["message"]["id"] = "later"   # a new message: it moves the session's end
d.update(uuid="later", timestamp=datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat())
open(p, "a").write(json.dumps(d) + "\n"); os.utime(p, (t, t))
EOF
"${H[@]}" scan >/dev/null 2>&1
has "$("${H[@]}" pending --json)" '"blk2"' "done, then the session went on: pending again"
