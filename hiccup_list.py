"""Which sessions the owner still sees in Claude Code. Shared by agent-hiccups and agent-clean (decision 47).

The archived mark lives in the Desktop app, not on this server, so the agent hands over the app's own session list
(session tool list_sessions, include_archived) with `agent-hiccups listed`, from its own transcript or a FILE. Terminal and editor sessions have no
archive: they are in the list while the transcript exists. No safe match: "unknown", never audited and never deleted.
"""
import collections, datetime, glob, json, math, os, re, time

LIST = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local/state"), "agent-stack", "desktop-sessions.json")
FRESH_S, NEAR_S = 3600, 120
LIST_TOOL = "mcp__ccd_session_mgmt__list_sessions"   # the full name: another server can have a tool of the same last part
SESSION_ID = r"[0-9A-Za-z_-]{2,64}"   # agent-clean puts an id into file patterns: no glob character, no path
VISIBLE = ("visible", "unmarked")  # unmarked: written by a Claude Code that did not name the app; audited, not deleted
WHY = {"archived": "archived in the Desktop app", "headless": "not in your session list (claude -p or SDK)",
       "unknown": "Desktop session: no match in a session list from the last hour", "unmarked": "cannot tell which app it is from"}


def repo_root(cwd):
    d = cwd
    while d and d != os.path.dirname(d):
        g = os.path.join(d, ".git")
        if os.path.isfile(g):   # linked worktree: its sessions belong to the main checkout
            with open(g, encoding="utf-8", errors="replace") as fh:
                main, sep, _ = fh.read().strip().replace("gitdir: ", "", 1).partition("/.git/worktrees/")
            main = os.path.normpath(os.path.join(d, main))   # git can write it relative
            return main if sep and os.path.isdir(main) else d
        if os.path.exists(g):
            return d
        d = os.path.dirname(d)
    return cwd


def full_ids(names, indexed, projects):
    """(full ids of the named sessions, each once; 1 when a name was refused, its KEEP line is printed).
    An exact id wins, else a start of 4 characters or more that one session has, audited or not."""
    # up to the first dot: X.orphaned-1.jsonl and X.jsonl.superseded-1 belong to session X
    known = {*indexed, *(os.path.basename(f).split(".")[0] for f in glob.glob(os.path.join(projects, "*", "*.jsonl*")))}
    ids, bad = {}, 0
    for n in names:
        hits = [n] if n in known else sorted(k for k in known if k.startswith(n))
        why = ("too short: give at least 4 characters of the id" if len(n) < 4 and n not in known else
               "unknown id" if not hits else
               f"ambiguous, {len(hits)} sessions match: {', '.join(hits)}" if len(hits) > 1 else
               "" if re.fullmatch(SESSION_ID, hits[0]) else f"only {hits[0]!r} matches, not a session id")
        if why:
            bad = 1
            print(f"KEEP     {n}  {why}")
        else:
            ids[hits[0]] = True
    return list(ids), bad


def jload_text(p):
    try:
        with open(p, encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return ""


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


def fresh(at):
    """From the last hour; a minute of clock difference is allowed."""
    return -60 <= time.time() - at < FRESH_S


def save(text, archived=False, at=None):
    """Keep the list of the Desktop app; archived: it was asked with include_archived; at: when the app gave it (default now). Returns its entries; raises ValueError when it is not one."""
    d = json.loads(text)
    d = d.get("sessions") if isinstance(d, dict) else d
    if not isinstance(d, list) or not all(isinstance(e, dict) and isinstance(e.get("isArchived"), bool) and e.get("cwd") for e in d):
        raise ValueError("every entry needs isArchived (true or false) and cwd")
    os.makedirs(os.path.dirname(LIST), exist_ok=True)
    with open(LIST + ".tmp", "w", encoding="utf-8") as fh:
        json.dump({"at": at or time.time(), "archived": archived, "sessions": d}, fh)
    os.replace(LIST + ".tmp", LIST)
    return d


def listed(files, archived):
    """`listed` without a file: what the app answered to the newest list call in the running session's own transcript.
    agent-clean deletes what is missing from it: a list that is old or may be partial is refused, an older call is never taken instead."""
    from hiccup_rules import text   # here, not at the top: agent-clean imports this module too
    asked, inp, cid, answers = 0, {}, None, {}
    for f in files:
        for d in records(f):
            m, at = d.get("message"), stamp(d.get("timestamp"))
            if d.get("type") not in ("assistant", "user") or not isinstance(m, dict):   # other records repeat old calls without a time
                continue
            for b in m["content"] if isinstance(m.get("content"), list) else []:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "tool_use" and b.get("name") == LIST_TOOL and (at or math.inf) >= asked:   # no time: it may be the newest
                    asked, inp, cid = at or math.inf, b.get("input"), str(b.get("id"))
                elif b.get("type") == "tool_result":
                    answers[str(b.get("tool_use_id"))] = at, "" if b.get("is_error") else b.get("content")
    at, answer = answers.get(cid, (0, ""))
    inp = inp if isinstance(inp, dict) else {"input": inp}
    try:
        rows = json.JSONDecoder().raw_decode(text(answer).lstrip())[0]   # plain text can follow the array
    except ValueError:
        rows = None
    limit, whole = inp.get("limit", 20), inp.get("include_archived") is True   # 20: the app's default
    why = ("no transcript of the running session" if not files else
           "no session list call in this session" if cid is None else
           "the newest list is filtered" if any(v is not None for k, v in inp.items() if k not in ("limit", "include_archived")) else
           "the newest list call has no readable answer" if not isinstance(rows, list) or not rows else
           "the newest list may be cut at its limit" if type(limit) is not int or len(rows) >= limit else
           "the newest list is not from the last hour" if not (fresh(asked) and fresh(at)) else
           "the newest list was asked without archived sessions" if archived and not whole else "")
    if why:
        raise ValueError(f"{why}: list all sessions again in this session (archived ones too, no filter, a high limit)" + ("" if files else ", or pass the whole list as FILE"))
    return save(json.dumps(rows), whole, at), at


def load():
    try:
        with open(LIST, encoding="utf-8") as fh:
            d = json.load(fh)
        return d["sessions"] if fresh(d["at"]) else []
    except (OSError, ValueError, KeyError, TypeError):
        return []


def has_archived():
    """True when a fresh list was kept with its archived sessions included."""
    try:
        with open(LIST, encoding="utf-8") as fh:
            d = json.load(fh)
        return d["archived"] is True and fresh(d["at"])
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


def numbered(path):
    """(line number, record) of a transcript."""
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if isinstance(d, dict):
                yield n, d


def records(path):
    return (d for _, d in numbered(path))


def brief(d, tools):
    """What one record says, "" for a snapshot, a mode change or thinking. tools: tool_use id -> name, filled on the way."""
    from hiccup_rules import text   # here, not at the top: agent-clean imports this module too
    c, out = (d.get("message") or {}).get("content"), []
    for b in c if isinstance(c, list) else [{"type": "text", "text": c}]:
        if not isinstance(b, dict):
            continue
        if b.get("type") == "tool_use":
            tools[b.get("id")], inp = b.get("name"), b.get("input") or {}
            out.append(f"{b.get('name')}: " + str(isinstance(inp, dict) and (inp.get("command") or inp.get("file_path")) or json.dumps(inp))[:2000])
        elif b.get("type") == "tool_result":
            out.append(f"{tools.get(b.get('tool_use_id'), '?')} {'error' if b.get('is_error') else 'result'}: {text(b.get('content'))[:2000]}")
        elif b.get("type") == "text" and b.get("text"):
            out.append(str(b["text"])[:2000])
    a = d.get("attachment") or {}
    if a.get("type") == "queued_command":   # sent while the agent was busy
        out.append(text(a.get("prompt"))[:2000])
    if d.get("type") == "system" and (d.get("hookErrors") or d.get("content")):
        out.append(str(d.get("hookErrors") or d["content"])[:2000])
    return " | ".join(out)


def around(transcript, findings, n):
    """Gives each evidence row "around": n records that say something before and after it; a record shows once per finding."""
    from hiccup_more import session_files
    from hiccup_rules import clean
    want, got = {}, {}
    for e in (e for f in findings for e in f["evidence"] if e["line"]):   # line 0: a hook event or two agents, no place to show
        want.setdefault(e["file"], set()).add(e["line"])
    for path in session_files(transcript):
        name = "main" if path == transcript else os.path.basename(path)
        if name not in want or not os.path.exists(path):
            continue
        keep, before, left, tools = got.setdefault(name, {}), collections.deque(maxlen=n), 0, {}
        for i, d in numbered(path):
            s = brief(d, tools)
            if not s and i not in want[name]:
                continue
            row = i, (d.get("timestamp"), d.get("type"), s)
            if i in want[name]:
                keep.update(before)
                left = n + 1
            if left:
                keep.update([row])
                left -= 1
            before.append(row)
    for f in findings:
        seen, marks = set(), {(e["file"], e["line"]) for e in f["evidence"]}
        for e in f["evidence"]:
            rows, e["around"] = got.get(e["file"], {}), []
            if e["line"] and e["line"] not in rows:
                e["around"].append("(this line is not in the transcript any more)")
            elif e["line"]:
                order = sorted(rows)
                i = order.index(e["line"])
                for k in order[max(0, i - n):i + n + 1]:
                    if (e["file"], k) not in seen:
                        seen.add((e["file"], k))
                        at, kind, s = rows[k]
                        at = datetime.datetime.fromtimestamp(stamp(at)).strftime("%Y-%m-%d %H:%M:%S") if at else "?"
                        e["around"].append(f"{'>' if (e['file'], k) in marks else ' '}{k}  {at}  {kind}  {clean(s, 300)}")


def lines(findings, cap):
    """What show prints of the findings: every header and evidence line, the records of --around while the whole stays under cap bytes."""
    rows, size = [], lambda x: len(x.encode(errors="replace")) + 1
    for f in findings:
        rows.append((0, f"\n{f['id']} {f['name']} x{f['count']} [{f['home']}] time {f['seconds']} s, tokens {f['tokens']} {f['note']}"))
        for e in f["evidence"]:
            rows += [(0, f"  {e['file']}:{e['line']}  {e['text']}")] + [(1, "    " + x) for x in e.get("around", [])]
    left, out = cap - sum(size(x) for record, x in rows if not record), []
    for record, x in rows:
        left -= size(x) if record else 0
        if not record or left >= 0:
            out.append(x)
    if left < 0 and len(out) < len(rows):
        out.append(f"\n(records cut at {cap // 1000} KB, every finding is listed: a smaller --around shows records of more findings)")
    return out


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
