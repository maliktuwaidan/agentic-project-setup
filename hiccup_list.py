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


def save(text):
    """Keep the list of the Desktop app. Returns its entries; raises ValueError when it is not one."""
    d = json.loads(text)
    d = d.get("sessions") if isinstance(d, dict) else d
    if not isinstance(d, list) or not all(isinstance(e, dict) and isinstance(e.get("isArchived"), bool) and e.get("cwd") for e in d):
        raise ValueError("every entry needs isArchived (true or false) and cwd")
    os.makedirs(os.path.dirname(LIST), exist_ok=True)
    with open(LIST + ".tmp", "w", encoding="utf-8") as fh:
        json.dump({"at": time.time(), "sessions": d}, fh)
    os.replace(LIST + ".tmp", LIST)
    return d


def load():
    try:
        with open(LIST, encoding="utf-8") as fh:
            d = json.load(fh)
        return d["sessions"] if time.time() - d["at"] < FRESH_S else []
    except (OSError, ValueError, KeyError, TypeError):
        return []


def state(sid, row, entries):
    """visible, archived, headless, unmarked or unknown. Entries that fit equally well must agree."""
    app = row.get("app") or ""
    hits = [e for e in entries if sid in (e.get("cliSessionId"), e.get("sessionId"))]
    sure = bool(hits)
    if not hits:
        here = [e for e in entries if os.path.realpath(e["cwd"]) == os.path.realpath(row.get("cwd") or "/")]
        near = [e for e in here if abs(stamp(e.get("lastActivityAt")) - (row.get("end") or 0)) <= NEAR_S]
        named = [e for e in here if e.get("title") in row.get("titles", [])]
        hits = [e for e in named if e in near] or named or near
    if not sure and (app in ("cli", "claude-vscode") or app and not app.startswith(("claude-desktop", "sdk-"))):
        return "visible"
    if hits and len({e["isArchived"] for e in hits}) == 1:
        return "archived" if hits[0]["isArchived"] else "visible"
    return "headless" if app.startswith("sdk-") and not hits else "unknown" if app else "unmarked"
