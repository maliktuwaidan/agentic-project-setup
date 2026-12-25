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
