"""Which sessions the owner still sees in Claude Code. Shared by agent-hiccups and agent-clean (decision 47).

The archived mark lives in the Desktop app, not on this server, so the agent hands over the app's own session list
(session tool list_sessions, include_archived) with `agent-hiccups listed FILE`. Terminal and editor sessions have no
archive: they are in the list while the transcript exists. No safe match: "unknown", never audited and never deleted.
"""
import datetime, json, os, time

LIST = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local/state"), "agent-stack", "desktop-sessions.json")
FRESH_S, NEAR_S = 3600, 120
VISIBLE = ("visible", "unmarked")   # unmarked: written by a Claude Code that did not name the app; audited, not deleted
WHY = {"archived": "archived in the Desktop app", "headless": "not in your session list (claude -p or SDK)",
       "unknown": "Desktop session: no match in a session list from the last hour", "unmarked": "cannot tell which app it is from"}


def facts(path):
    """App, folder and titles written in a transcript."""
    app, cwd, titles = "", "", set()
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if '"entrypoint"' not in line and "itle" not in line and cwd:
                continue
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if not isinstance(d, dict):
                continue
            app, cwd = d.get("entrypoint") or app, cwd or d.get("cwd") or ""
            if d.get("type") in ("custom-title", "ai-title"):
                titles |= {t for t in (d.get("customTitle"), d.get("aiTitle")) if isinstance(t, str) and t}
    return {"app": app, "cwd": cwd, "titles": sorted(titles)}


def stamp(v):
    """Seconds since 1970 from ISO text, seconds or milliseconds; 0 when it is none of these."""
    if isinstance(v, (int, float)):
        return v / 1000 if v > 1e11 else v
    try:
        return datetime.datetime.fromisoformat(str(v).replace("Z", "+00:00")).timestamp()
    except ValueError:
        return 0


def save(text, archived=False):
    """Keep the list of the Desktop app; archived: it was asked with include_archived. Returns its entries; raises ValueError when it is not one."""
    d = json.loads(text)
    d = d.get("sessions") if isinstance(d, dict) else d
    if not isinstance(d, list) or not all(isinstance(e, dict) and isinstance(e.get("isArchived"), bool) and e.get("cwd") for e in d):
        raise ValueError("every entry needs isArchived (true or false) and cwd")
    os.makedirs(os.path.dirname(LIST), exist_ok=True)
    with open(LIST + ".tmp", "w", encoding="utf-8") as fh:
        json.dump({"at": time.time(), "archived": archived, "sessions": d}, fh)
    os.replace(LIST + ".tmp", LIST)
    return d


def load():
    try:
        with open(LIST, encoding="utf-8") as fh:
            d = json.load(fh)
        return d["sessions"] if time.time() - d["at"] < FRESH_S else []
    except (OSError, ValueError, KeyError, TypeError):
        return []


def has_archived():
    """True when a fresh list was kept with its archived sessions included."""
    try:
        with open(LIST, encoding="utf-8") as fh:
            d = json.load(fh)
        return d["archived"] is True and time.time() - d["at"] < FRESH_S
    except (OSError, ValueError, KeyError, TypeError):
        return False


def related(a, b):
    """Same folder, or one holds the other (a worktree under .claude/worktrees/ and its repo)."""
    a, b = os.path.realpath(a or "/"), os.path.realpath(b or "/")
    return os.path.commonpath([a, b]) in (a, b)


def match(sid, row, entries, loose=False):
    """(entries that fit the session best, whether one names its id). loose: a folder also fits its parents and children."""
    hits = [e for e in entries if sid in (e.get("cliSessionId"), e.get("sessionId"))]
    sure = bool(hits)
    if not hits:
        same = related if loose else lambda a, b: os.path.realpath(a) == os.path.realpath(b or "/")
        here = [e for e in entries if same(e["cwd"], row.get("cwd"))]
        near = [e for e in here if abs(stamp(e.get("lastActivityAt")) - (row.get("end") or 0)) <= NEAR_S]
        named = [e for e in here if e.get("title") in row.get("titles", [])]
        hits = [e for e in named if e in near] or named or near
    return hits, sure


def state(sid, row, entries):
    """visible, archived, headless, unmarked or unknown. Entries that fit equally well must agree."""
    app = row.get("app") or ""
    hits, sure = match(sid, row, entries)
    if not sure and (app in ("cli", "claude-vscode") or app and not app.startswith(("claude-desktop", "sdk-"))):
        return "visible"
    if hits and len({e["isArchived"] for e in hits}) == 1:
        return "archived" if hits[0]["isArchived"] else "visible"
    return "headless" if app.startswith("sdk-") and not hits else "unknown" if app else "unmarked"


def records(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if isinstance(d, dict):
                yield d


def pick(files, q):
    """Transcripts named by an id or id prefix, or whose title holds every word of q (any case). An exact id wins."""
    sid = lambda f: os.path.basename(f)[:-6]
    if exact := [f for f in files if sid(f) == q]:
        return exact
    words = q.lower().split()
    if not words:
        return []
    # an id prefix can also be a title word ("add", "cafe"): both kinds are candidates, the owner picks
    return [f for f in files if sid(f).startswith(q) or any(all(w in t.lower() for w in words) for t in facts(f)["titles"])]


def said(files, q, full=False):
    """What the owner typed, answered in the question tool and allowed at a permission prompt, oldest first."""
    from hiccup_more import typed   # here, not at the top: agent-clean imports this module too
    hits, name = pick(files, q), lambda f: f"{os.path.basename(f)[:-6]}  {' | '.join(facts(f)['titles']) or '(no title)'}"
    if len(hits) != 1:
        print(f"agent-hiccups said: {len(hits) or 'no'} sessions match {q!r}" + "".join("\n  " + name(f) for f in hits))
        return 1
    tools, out = {}, []
    for d in records(hits[0]):
        c, at = (d.get("message") or {}).get("content"), stamp(d.get("timestamp"))
        blocks = [b for b in c if isinstance(b, dict)] if isinstance(c, list) else []
        if d.get("type") == "assistant":
            tools.update((b.get("id"), (b.get("name"), b.get("input") or {})) for b in blocks if b.get("type") == "tool_use")
        if d.get("type") != "user":
            continue
        if (d.get("origin") or {}).get("kind") == "human":
            text = typed(c if isinstance(c, str) else "\n".join(str(b.get("text", "")) for b in blocks if b.get("type") == "text"))
            out += [(at, "prompt", text)] if text else []
            continue
        tool, inp = tools.get(next((b.get("tool_use_id") for b in blocks if b.get("tool_use_id")), None), ("?", {}))
        res, pd = d.get("toolUseResult"), d.get("permissionDecision") or {}
        if tool == "AskUserQuestion" and isinstance(res, dict) and isinstance(res.get("answers"), dict):
            heads = {x.get("question"): x.get("header") for x in res.get("questions") or [] if isinstance(x, dict)}
            out += [(at, "answer", f"{heads.get(k) or k}: {v}") for k, v in res["answers"].items()]
        elif pd.get("source") in ("user_temporary", "user_reject") and isinstance(inp, dict):   # the owner clicked at a permission prompt
            what = inp.get("command") or inp.get("file_path") or json.dumps(inp)
            out.append((at, "allowed " + str(pd.get("grantScope") or "") if pd.get("decision") == "accept" else "denied", f"{tool}: {what}"))
    print(name(hits[0]))
    for at, kind, text in sorted(out, key=lambda x: x[0]):
        text = " ".join(str(text).split())
        print(f"{datetime.datetime.fromtimestamp(at).strftime('%Y-%m-%d %H:%M') if at else '?'}  {kind}  {text if full or len(text) <= 300 else text[:300] + '...'}")
    return 0
