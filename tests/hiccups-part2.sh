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
[ "$(sd widget CACHE)" = "$o" ] && ok "said: title words find the session" || no "said: title words"
sd zebra >/dev/null; [ $? = 1 ] && ok "said: unknown word exits 1" || no "said: unknown word exit"

echo "A8 from the command's own start, a hook A6 inside A1, B5 release over 200k"
PYTHONPATH="$KIT/tests" PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys, time; from hiccup_fixtures import timing; timing(sys.argv[1], sys.argv[2], time.time() - 3600, sys.argv[3])' \
  "$T/home/.claude/projects" "$T/repo-a" "$XDG_STATE_HOME/agent-stack/hiccups/live"
"${H[@]}" scan >/dev/null 2>&1
for c in "t8a n A8 classifier-denial" "t8b n A8 queue-hold" "t8c n A8 verdict-wait-then-5s" "t8d y A8 130s-from-start" "da1 y A1 three-errors" "da1 n A6 denials-already-in-A1" \
         "perm1 n A8 permission-wait" "perm1 y D8 permission-wait" "perm2 y A8 idle-notice-only" "perm3 y A8 130s-after-the-prompt" "dup1 n A9 call-stored-twice" \
         "da2 y A6 lone-denial" "rel1 y B5 merge-at-250k" "rel5 y B5 push-main-at-233k" "rel6 y B5 make-deploy-at-424k" "rel2 n B5 merge-at-150k" \
         "rel3 n B5 read-only-at-250k" "rel4 n B5 subagent-at-250k" "rel7 n B5 feature-branch-push" \
         "nam1 n B5 read-a-deploy-file" "nam2 n B5 python-edits-a-deploy-file" "nam3 n B5 quoted-or-syntax-check" "shp1 y B5 ship-script-after-cd" "shp2 y B5 bash-ship-script" \
         "shp3 y B5 deploy-over-ssh" "shp4 n B5 ship-at-150k" "img1 n A3 same-path-new-image" "img2 y A3 same-image-4-times"; do set -- $c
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
