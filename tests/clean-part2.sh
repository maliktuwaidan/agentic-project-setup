# shellcheck shell=bash
# agent-clean sessions: open TODO rows stop a delete until they are saved. Sourced by clean-test.sh (its C, has, yes_, not_, P, R, T).
echo "== open TODO rows"
python3 - "$P" "$R" "$XDG_STATE_HOME/agent-stack/hiccups/repo-x/index.json" <<'PY'
import datetime, json, os, sys, time
P, R, idx = sys.argv[1:]; now = time.time() - 7200; rows = json.load(open(idx))
table = lambda *r: "**ANSWER**\nDone.\n\n**TODO**\n\n|#|Todo|Action|\n|-|---|---|\n" + "".join(f"|{i}|{x}|do it|\n" for i, x in enumerate(r, 1)) + "\nfooter |x|"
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
echo "- rotate key; call owner" > "$T/open.md"
out="$(C sessions todo-open --yes --open-saved "$T/open.md")"
has "$out" '^DELETED +todo-open' "rows saved: deleted"; has "$out" 'rotate key' "rows printed on delete too"
not_ "transcript gone" test -e "$P/todo-open.jsonl"
out="$(C sessions todo-none todo-empty --yes)"
has "$out" '^DELETED +todo-none' "no TODO table: deleted as before"; has "$out" '^DELETED +todo-empty' "last table has no rows: deleted"
