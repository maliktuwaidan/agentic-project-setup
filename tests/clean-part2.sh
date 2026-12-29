# shellcheck shell=bash
# agent-clean sessions: open TODO rows stop a delete until they are saved. Sourced by clean-test.sh (its C, has, yes_, not_, P, R, T).
echo "== open TODO rows"
python3 - "$P" "$R" "$XDG_STATE_HOME/agent-stack/hiccups/repo-x/index.json" <<'PY'
import datetime, json, os, sys, time
P, R, idx = sys.argv[1:]; now = time.time() - 7200; rows = json.load(open(idx))
table = lambda *r: "**ANSWER**\nDone.\n\n**TODO**\n\n|#|Todo|Action|\n|-|---|---|\n" + "".join(f"|{i}|{x}|do it|\n" for i, x in enumerate(r, 1)) + "\nState: done |x|"
say = lambda t, who="assistant": {"type": who, "cwd": R, "gitBranch": "main", "message": {"role": who, "content": [{"type": "text", "text": t}]}}
for sid, recs in {
    "todo-open": [say(table("old row")), say(table("rotate key", "call owner")), say("ok, noted")],
    "todo-none": [say(table("typed by the owner"), "user"), say("**ANSWER**\nAll done, no TODO left.\n\n|a|b|\n|-|-|\n|1|2|")],
    "todo-empty": [say(table("done since")), say(table())]}.items():
    f = f"{P}/{sid}.jsonl"
    open(f, "w").write("".join(json.dumps(x) + "\n" for x in recs)); os.utime(f, (now, now))
    rows[sid] = {"mtime": now, "app": "cli", "cwd": R, "end": now, "titles": [sid], "audited": True, "audited_on": str(datetime.date.today()), "repo": R}
json.dump(rows, open(idx, "w"))
PY
out="$(C sessions todo-open)"
has "$out" '^KEEP +todo-open  2 open TODO row' "plan: open rows keep the session"
out="$(C sessions todo-open --yes)"
has "$out" '^KEEP +todo-open  2 open TODO row.*--open-saved' "--yes: refused, names the flag"
has "$out" '^ +\|1\|rotate key\|do it\|$' "first row printed"; has "$out" '^ +\|2\|call owner\|do it\|$' "second row printed"
has "$(grep -cE 'old row|footer|Todo\|' <<<"$out")" '^0$' "only the rows of the last table"
not_ "a refused session exits non-zero" C sessions todo-open --yes
: > "$T/empty.md"
has "$(C sessions todo-open --yes --open-saved "$T/empty.md")" 'missing or empty.*nothing changed' "empty file: refused"
has "$(C sessions todo-open --yes --open-saved "$T/nowhere.md")" 'missing or empty.*nothing changed' "missing file: refused"
has "$(C sessions todo-open --yes --open-saved "$T")" 'missing or empty.*nothing changed' "a folder: refused"
yes_ "transcript still there" test -f "$P/todo-open.jsonl"
echo "- rotate key; call owner; todo-opener" > "$T/open.md"
has "$(C sessions todo-open --yes --open-saved "$T/open.md")" '^KEEP +todo-open  .*does not name this session' "a file without the session id: refused"
mkdir -p "$P/todo-open"; echo "todo-open: rotate key" > "$P/todo-open/open.md"; ln -s "$P/todo-open/open.md" "$T/link.md"
for f in "$P/todo-open/open.md" "$T/link.md" "$P/todo-open.jsonl"; do
  has "$(C sessions todo-none todo-open --yes --open-saved "$f")" 'inside a session that would be deleted.*nothing changed' "a file the delete removes: refused"
done
mkdir -p "$T/wt-saved"; echo gitdir > "$T/wt-saved/.git"; echo "todo-open: rotate key" > "$T/wt-saved/open.md"; cp "$HOME/agents.json" "$T/agents.bak"
echo "[{\"sessionId\": \"todo-open\", \"id\": \"bg9\", \"cwd\": \"$T/wt-saved\", \"state\": \"done\"}]" > "$HOME/agents.json"
has "$(C sessions todo-open --yes --open-saved "$T/wt-saved/open.md")" 'inside a session that would be deleted' "a file in the worktree of a background session: refused"
echo "[{\"sessionId\": \"todo-open\", \"cwd\": \"$R\", \"status\": \"idle\"}]" > "$HOME/agents.json"
out="$(C sessions todo-open --yes)"
has "$out" '^KEEP +todo-open  still open' "an open session stays"; has "$out" 'rotate key' "its open rows are shown too"
cp "$T/agents.bak" "$HOME/agents.json"
yes_ "nothing deleted so far" test -f "$P/todo-open.jsonl" -a -f "$P/todo-none.jsonl"
echo "todo-ope: rotate key; call owner" > "$T/open.md"   # the first 8 characters are enough
out="$(C sessions todo-open --yes --open-saved "$T/open.md")"
has "$out" '^DELETED +todo-open' "rows saved: deleted"; has "$out" 'rotate key' "rows printed on delete too"
not_ "transcript gone" test -e "$P/todo-open.jsonl"
out="$(C sessions todo-none todo-empty --yes)"
has "$out" '^DELETED +todo-none' "no TODO table: deleted as before"; has "$out" '^DELETED +todo-empty' "last table has no rows: deleted"

echo "== TODO headings and sections, each in its own transcript"
python3 - "$P" "$R" "$XDG_STATE_HOME/agent-stack/hiccups/repo-x/index.json" "$T" <<'PY'
import datetime, json, os, sys, time
P, R, idx, T = sys.argv[1:]; now = time.time() - 7200; rows = json.load(open(idx))
FULL, NONE = "\n\n|#|Todo|\n|-|---|\n|1|rotate key|\n", "\n\n|#|Todo|\n|-|---|\n"
keep = {f"form-{n}": h + FULL for n, h in enumerate((
    "**todo**", "**Todo**", "## Todo", "###### TODO", "> **TODO**", "## 4. Todo", "4. **TODO**", "## **TODO**", "**TODO:**", "**TODO**:",
    "## TODO:", "Todo table", "**Todo table**", "## Todo table", "TODO", "todo:", "**TODO** (for you)", "Done. **TODO**", "## 4 TODO", "**TO DO (YOU):**", "**YOUR TODO:**",
    "## \U0001f4cb TODO", "## Remaining TODO", "TODO (for you)", "Done. **TODO:**", "**\u2705 TODO**", "**Still TODO:**", "## Next steps / TODO", "## What is left (TODO)", "<b>TODO</b>"))}
keep |= {
    "body-bullet": "**TODO**\n\n- rotate key", "body-number": "## Todo\n1. rotate key", "body-intro": "**TODO**\nFor you:\n" + FULL,
    "body-indent": "**TODO**" + FULL.replace("|#", "   |#").replace("|-|", "   |-|").replace("|1", "   |1"),
    "body-nopipe": "**TODO**\n\n# | Todo\n- | ---\n1 | rotate key", "body-second": "**TODO**" + NONE + FULL, "body-quoted": "> **TODO**" + FULL.replace("\n", "\n> "),
    "body-prose": "**TODO**\nplease rotate key", "body-inline": "TODO: rotate key", "body-bold-inline": "**TODO:** rotate key" + NONE,
    "body-mixed": "**TODO**" + NONE + "\n- rotate key", "body-sub": "**TODO**\n\n### For you\n- rotate key", "body-long": "**TODO**\nrotate key " + "x" * 9000 + "\nline" * 50,
    "body-both": "**TODO**" + FULL + "\n- call owner about rotate key", "body-no-none": "**TODO**\nnone\n- rotate key",
    "body-other-list": "**Remaining TODO**\n- rotate key", "body-item": "- **TODO:** rotate key", "body-after": "**TODO**" + NONE + "\nStill open: rotate key before Friday.",
    "body-split": "**TODO**" + NONE + "\n|1|rotate key|", "body-nohead": "**TODO**\n\n|1|rotate key|\n|-|-|\n", "body-two": "## TODO (me)\n- rotate key\n\n## TODO (YOU)\nnone",
    "body-headless": "Done." + FULL, "body-headless-top": FULL.strip(), "body-colon": "The remaining todos are:\n- rotate key", "body-no-but": "## No TODO left but:\n- rotate key",
    "body-state": "**TODO**\nState: rotate key", "body-fence":"```git push```\n**TODO:** rotate key", "body-fence4": "````\n```\n````\n**TODO:** rotate key"}
gone = {
    "none-word": "**TODO**\n\nNone.", "none-nothing": "## Todo\nnothing", "none-dash": "TODO\n-", "none-inline": "**TODO:** none", "none-item": "## TODO\n- none",
    "none-row": "**TODO**" + NONE + "|-|none|\n", "none-next": "## TODO" + NONE + "\n## Notes\n- a note", "none-foot": "**TODO**" + NONE + "\nState: step 1 of 2", "none-headless": "Done." + NONE, "none-other": "## Remaining TODO\nnone",
    "none-sub": "**TODO**" + NONE + "\n**For you**\n- a", "none-prose": "TODO files stay as they are\n- a", "none-name": "**TODO.md** is written\n- a"}
names = {**keep, **gone, "none-later": "x", "broken-todo": "x", "broken-other": "x", "dir-todo": "x"}
say = lambda t: json.dumps({"type": "assistant", "cwd": R, "gitBranch": "main", "message": {"content": [{"type": "text", "text": "Report."}, {"type": "text", "text": t}]}}) + "\n"
for sid, t in names.items():
    f = f"{P}/{sid}.jsonl"
    body = say(t)
    if sid == "none-later": body = say("**TODO**" + FULL) + say("## Todo\nnone")
    if sid == "broken-todo": body = say("ok") + say("**TODO**" + FULL)[:-9] + "\n" + say("done")
    if sid == "broken-other": body = say("ok") + say("no rows here")[:-9] + "\n"
    if sid == "dir-todo": os.mkdir(f)   # cannot be read, also not by root
    else: open(f, "w").write(body)
    os.utime(f, (now, now))
    rows[sid] = {"mtime": now, "app": "cli", "cwd": R, "end": now, "titles": [sid], "audited": True, "audited_on": str(datetime.date.today()), "repo": R}
json.dump(rows, open(idx, "w"))
open(T + "/keep", "w").write("\n".join(keep) + "\n"); open(T + "/gone", "w").write("\n".join(gone) + "\nnone-later\nbroken-other\n")
PY
# shellcheck disable=SC2046
out="$(C sessions dir-todo broken-todo $(cat "$T/keep" "$T/gone"))"
while read -r s; do has "$out" "^KEEP +$s  [0-9]+ open TODO row" "$s: kept"; has "$(awk -v s="$s" '$2 == s { p = 1; next } /^[A-Z]/ { p = 0 } p' <<<"$out")" 'rotate key' "$s: its row is shown"; done < "$T/keep"
while read -r s; do has "$out" "^DELETE +$s  " "$s: nothing open"; done < "$T/gone"
has "$out" '^KEEP +broken-todo  ' "a broken line that mentions TODO: kept"
has "$out" '^KEEP +dir-todo  cannot read transcript' "an unreadable transcript is kept, the batch goes on"
has "$(awk '$2 == "body-long" { p = 1; next } /^[A-Z]/ { p = 0 } p' <<<"$out" | wc -lc | awk '{ print ($1 < 15 && $2 < 1500) ? "short" : "long" }')" short "a long section is cut"
has "$out" 'call owner about rotate key' "a list beside the table is shown too"
printf 'form-0: rotate key\n' > "$T/open.md"
out="$(C sessions form-0 form-1 --yes --open-saved "$T/open.md")"
has "$out" '^DELETED +form-0' "named in the file: deleted"; has "$out" '^KEEP +form-1  .*does not name' "not named in the file: kept"

echo "== a session named by the start of its id"
python3 - "$HOME/.claude/projects" "$R" "$XDG_STATE_HOME/agent-stack/hiccups/repo-x/index.json" <<'PY'
import datetime, json, os, sys, time
D, R, idx = sys.argv[1:]; now = time.time() - 7200; rows = json.load(open(idx)); os.mkdir(D + "/p2")
def tr(path, text="ok"):
    open(path, "w").write(json.dumps({"type": "assistant", "cwd": R, "gitBranch": "feat/left", "message": {"content": [{"type": "text", "text": text}]}}) + "\n"); os.utime(path, (now, now))
for sid in ("uniq-1111-aa", "ambi-1111", "ambi-2222", "exac-1", "exac-1-more", "mixd-1111", "tiny-1111", "busy-1111", "star*1", "rowz-1111-aa", "gone-1111"):
    if sid != "gone-1111": tr(f"{D}/p/{sid}.jsonl", "**TODO**\n- rotate key" if sid == "rowz-1111-aa" else "ok")
    rows[sid] = {"mtime": now, "app": "cli", "cwd": R, "end": now, "titles": [sid], "audited": True, "audited_on": str(datetime.date.today()), "repo": R}
tr(f"{D}/p/uniq-1111-aa.orphaned-1.jsonl"); tr(f"{D}/p2/mixd-2222.jsonl"); tr(f"{D}/p2/raww-1111.jsonl")
json.dump(rows, open(idx, "w"))
PY
all_() { find "$HOME/.claude/projects" -name '*.jsonl' | sort; }
# start_ <text> <regex of the line> <name>...: refused with exit 1 and nothing deleted, without and with --yes
start_() {
  local t="$1" re="$2" y before; shift 2; before="$(all_)"
  for y in "" --yes; do
    out="$(C sessions "$@" ${y:+"$y"}; echo "exit $?")"
    has "$out" "$re" "$t${y:+, --yes}"; has "$out" '^exit 1$' "$t${y:+, --yes}: exit 1"
    if [ "$(all_)" = "$before" ]; then ok "$t${y:+, --yes}: every transcript stays"; else no "$t${y:+, --yes}: a transcript is gone"; fi
  done
}
start_ "ambiguous start" '^KEEP +ambi  ambiguous.*: ambi-1111, ambi-2222$' ambi
start_ "start shared with an unaudited transcript of another project" '^KEEP +mixd  ambiguous.*: mixd-1111, mixd-2222$' mixd
start_ "unknown id" '^KEEP +nope-1111  unknown id$' nope-1111
not_ "an unknown id is not called deleted" grep -q 'already deleted' <<<"$out"
start_ "start under 4 characters" '^KEEP +tin  too short.*4 characters' tin
start_ "id of the index with no transcript, by its start" '^KEEP +gone-1111  no transcript \(already deleted\)$' gone
start_ "the running session by its start" '^KEEP +sess-cur  this session' sess-cu
start_ "an unaudited session by its start" '^KEEP +raww-1111  not audited' raww
start_ "a file name that is no session id" '^KEEP +star  .*not a session id' star
start_ "a glob character" 'not a session id' 'uniq*'
start_ "a path" 'not a session id' ../p/uniq
start_ "open rows by a start: the full id is asked for" '^KEEP +rowz-1111-aa  [0-9]+ open TODO row' rowz
echo '[{"sessionId": "busy-1111", "cwd": "/", "status": "idle"}]' > "$HOME/agents.json"
start_ "an open session by its start" '^KEEP +busy-1111  still open' busy
cp "$T/agents.bak" "$HOME/agents.json"
before="$(all_)"; out="$(C sessions uniq uniq-1111-aa; echo "exit $?")"
has "$out" '^DELETE +uniq-1111-aa  .*feat/left' "unique start: planned under the full id"; has "$out" '^exit 0$' "unique start: exit 0"
has "$(grep -c uniq <<<"$out")" '^1$' "two names for one session: handled once"
if [ "$(all_)" = "$before" ]; then ok "the plan deletes nothing"; else no "the plan deleted a transcript"; fi
out="$(C sessions uniq ambi --yes; echo "exit $?")"
has "$out" '^DELETED +uniq-1111-aa  ' "unique start, --yes: deleted"; has "$out" '^KEEP +ambi  ambiguous' "the other name is judged on its own"; has "$out" '^exit 1$' "one name refused: exit 1"
if [ "$(all_)" = "$(grep -v /uniq-1111-aa <<<"$before")" ]; then ok "only that session is gone"; else no "not only that session is gone"; fi
has "$(tail -1 "$LOG")" $'\tuniq-1111-aa\tfeat/left$' "the log holds the full id"
echo "rowz: rotate key" > "$T/open.md"
has "$(C sessions rowz --yes --open-saved "$T/open.md")" '^KEEP +rowz-1111-aa  .*does not name' "--open-saved: the typed start is not enough"
echo "rowz-1111-aa: rotate key" > "$T/open.md"; before="$(all_)"
out="$(C sessions rowz exac-1 --yes --open-saved "$T/open.md"; echo "exit $?")"
has "$out" '^DELETED +rowz-1111-aa  ' "--open-saved: judged by the full id"; has "$out" '^DELETED +exac-1  ' "an exact id wins over a longer one"; has "$out" '^exit 0$' "both deleted: exit 0"
if [ "$(all_)" = "$(grep -v -e /rowz-1111-aa -e '/exac-1\.' <<<"$before")" ]; then ok "the longer id stays"; else no "not only the two named are gone"; fi

echo "== a start counts only when every source of ids was read"
D="$HOME/.claude/projects"; X="$XDG_STATE_HOME/agent-stack/hiccups"
python3 - "$D" "$R" "$X/repo-x/index.json" <<'PY'
import datetime, json, os, sys, time
D, R, idx = sys.argv[1:]; now = time.time() - 7200; rows = json.load(open(idx)); os.mkdir(D + "/shut")
for f in ("p/lock-1111.jsonl", "shut/lock-2222.jsonl", "p/live-1111.jsonl", "p/curr-1111.jsonl", "p/orph-1111.jsonl", "p/orph-1111.orphaned-1.jsonl", "p/supr-1111.jsonl", "p2/supr-2222.jsonl.superseded-1"):
    open(f"{D}/{f}", "w").write(json.dumps({"type": "assistant", "cwd": R, "gitBranch": "main", "message": {"content": [{"type": "text", "text": "ok"}]}}) + "\n"); os.utime(f"{D}/{f}", (now, now))
    if f.startswith("p/"):   # agent-hiccups indexes a file under its name without .jsonl
        rows[f[2:-6]] = {"mtime": now, "app": "cli", "cwd": R, "end": now, "titles": [f], "audited": True, "audited_on": str(datetime.date.today()), "repo": R}
json.dump(rows, open(idx, "w"))
PY
start_ "start shared with a session that has only a superseded copy" '^KEEP +supr  ambiguous.*: supr-1111, supr-2222$' supr
has "$(C sessions orph)" '^DELETE +orph-1111  ' "an indexed orphaned copy is the same session, not a second one"
echo '[{"sessionId": "live-2222", "cwd": "/", "status": "idle"}, {"cwd": "/"}]' > "$HOME/agents.json"
start_ "start shared with an open session that has no transcript yet" '^KEEP +live  ambiguous.*: live-1111, live-2222$' live
cp "$T/agents.bak" "$HOME/agents.json"
CLAUDE_CODE_SESSION_ID=curr-2222 start_ "start shared with the running session that has no transcript yet" '^KEEP +curr  ambiguous.*: curr-1111, curr-2222$' curr
mv "$D/shut" "$T/shut"; ln -s "$T/nowhere" "$D/shut"
start_ "a project folder that is a broken link" '^KEEP +lock  cannot read .*/projects/shut\b' lock
rm "$D/shut"; mkdir "$X/repo-bad"; echo '{' > "$X/repo-bad/index.json"
start_ "an index that cannot be read" '^KEEP +lock  cannot read .*/repo-bad/index.json\b' lock
rm -r "$X/repo-bad"; mv "$T/shut" "$D/shut"
if [ "$(id -u)" = 0 ]; then echo "  SKIP a project folder of mode 000: root can read it"; else
  chmod 000 "$D/shut"
  start_ "a project folder that cannot be read" '^KEEP +lock  cannot read .*/projects/shut\b' lock
  has "$(C sessions lock-1111 --yes)" '^DELETED +lock-1111  ' "the exact id still works beside it"
  chmod 700 "$D/shut"; yes_ "the session in that folder stays" test -f "$D/shut/lock-2222.jsonl"
fi
