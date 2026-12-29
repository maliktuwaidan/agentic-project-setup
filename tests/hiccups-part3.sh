# agent-hiccups listed without a file, and done by a unique start of an id. Sourced by hiccups-test.sh (its ok, no, has, hasnt, H, T).
echo "listed from the transcript"
mkdir -p "$T/ls/repo/.git" "$T/ls/repo/sub" "$T/ls/other/.git"
LS() { (cd "$T/ls/repo/sub" && CLAUDE_CONFIG_DIR="$T/ls/cfg" XDG_STATE_HOME="$T/ls/state" "${H[@]}" listed "$@" 2>&1); }
kept() { python3 -c 'import json, sys, time; d = json.load(open(sys.argv[1])); print(d["archived"], len(d["sessions"]), round((time.time() - d["at"]) / 60))' "$T/ls/state/agent-stack/desktop-sessions.json"; }
# fx FILE REPO AGE_MIN|none TOOL ARCHIVED VISIBLE [str]: one tool call and its result, a list followed by plain text
fx() { python3 - "$T/ls" "$@" <<'EOF'
import datetime, json, os, sys
T, name, repo, age, tool, arch, vis = sys.argv[1:8]
rows = [{"sessionId": f"local_{i}", "title": f"t{i}", "cwd": "/srv/x", "isArchived": i < int(arch)} for i in range(int(arch) + int(vis))]
out = json.dumps(rows, indent=1) + "\n\nOnly sessions of this connection are shown."
ts = {} if age == "none" else {"timestamp": (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=int(age))).isoformat().replace("+00:00", "Z")}
use = {"type": "tool_use", "id": f"{tool}{age}", "name": tool, "input": {}}
res = {"type": "tool_result", "tool_use_id": use["id"], "content": out if len(sys.argv) > 8 else [{"type": "text", "text": out}]}
p = os.path.join(T, "cfg/projects", repo, name + ".jsonl"); os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p, "a") as fh:
    for role, b in (("assistant", use), ("user", res)):
        fh.write(json.dumps({"type": role, "cwd": os.path.join(T, repo), **ts, "message": {"role": role, "content": [b]}}) + "\n")
EOF
}
refused() { o="$(LS "${@:2}")"; r=$?; [ "$r" = 1 ] && has "$o" "no session list" "$1" || no "$1: exit $r, $o"; }
refused "no transcript: refused"
fx a repo 5 Read 1 1; fx b other 5 mcp__app__list_sessions 1 1; fx a repo none mcp__app__list_sessions 1 1
refused "a list printed by another tool, of another project or without a time does not count"
fx a repo 61 mcp__app__list_sessions 1 1
refused "a list older than 1 hour is refused"
[ -e "$T/ls/state/agent-stack/desktop-sessions.json" ] && no "nothing kept after a refusal" || ok "nothing kept after a refusal"
fx a repo 50 mcp__app__list_sessions 2 1 str; has "$(LS)" "for 10 min: 3 sessions, 2 archived" "a list is taken, text after it is ignored, the hour runs from the list"
fx c repo 40 mcp__app__list_sessions 1 1; fx a repo 45 mcp__app__list_sessions 3 3
has "$(LS)" "2 sessions, 1 archived" "the newest result wins over transcripts and lines"
[ "$(kept)" = "True 2 40" ] && ok "archived rows: kept as asked with archived ones, with the list's own time" || no "kept: $(kept)"
fx c repo 30 mcp__app__list_sessions 0 2
refused "--archived is refused when the newest list has no archived row" --archived
[ "$(kept)" = "True 2 40" ] && ok "and the earlier list stays" || no "after a refused --archived: $(kept)"
LS >/dev/null; [ "$(kept)" = "False 2 30" ] && ok "no archived row: never kept as asked with archived ones" || no "kept without archived rows: $(kept)"

echo "done by the start of an id"
dn() { XDG_STATE_HOME="$T/dn" "${H[@]}" "done" "$@" 2>&1; }
marks() { python3 -c 'import json, sys; print(*sorted(k for k, r in json.load(open(sys.argv[1])).items() if r["audited"]))' "$T/dn/agent-stack/hiccups/x-000000/index.json"; }
mkdir -p "$T/dn/agent-stack/hiccups/x-000000"
python3 -c 'import json; print(json.dumps({k: {"end": 1, "ids": [], "audited": False, "fp": []} for k in ("ab1", "ab2", "ab23", "cd45")}))' > "$T/dn/agent-stack/hiccups/x-000000/index.json"
o="$(dn ab)"; r=$?; [ "$r" = 1 ] && has "$o" "ab23" "done: several matches are listed, exit 1" || no "done ab: exit $r, $o"
dn "" >/dev/null; [ $? = 1 ] && ok "done: an empty id is refused" || no "done: empty id"
[ -z "$(marks)" ] && ok "done: an ambiguous or empty id marks nothing" || no "marked: $(marks)"
has "$(dn cd)" "audited: cd45" "done: a unique start, the full id is printed"
dn ab2 >/dev/null; [ "$(marks)" = "ab2 cd45" ] && ok "done: an exact id wins over a start" || no "marked: $(marks)"
