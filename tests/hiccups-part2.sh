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
for p in 'sudo + " -u" * 200 + " ls;"' 'sudo + " -u x" * 200 + " ls"' 'sudo + " -n" * 200 + " ls"' '"a run -- " * 200 + "ls"' '"A=1 " * 200 + "ls"' '"timeout 5 " * 200 + "ls"' '"git push " * 200 + "x"'; do
  t="$(PYTHONPATH="$KIT" PYTHONDONTWRITEBYTECODE=1 timeout 5 python3 -c "
import time; from hiccup_more import releases
sudo = 'sudo'; s = time.time(); r = releases($p); print('fast' if not r and time.time() - s < 0.1 else 'slow')")"
  [ "$t" = fast ] && ok "B5 under 0.1 s: $p" || no "B5 slow: $p"
done
