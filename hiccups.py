#!/usr/bin/env python3
"""agent-hiccups: find hiccups (errors, loops, waits, owner corrections) in Claude Code sessions, for /retro.

  agent-hiccups scan [--days N|all] [--project PATH]   analyse new or changed sessions, save details
  agent-hiccups pending [--limit N|all] [--project PATH] [--count] [--json]   sessions not audited yet (flagged first)
  agent-hiccups listed                      keep the Desktop app's session list, so archived sessions are left out: the newest one this session asked for (no filter, high limit)
  agent-hiccups listed FILE|- [--archived]  the same from a file (JSON)
  agent-hiccups show SESSION [--json]       findings, time lost, tokens, transcript lines; SESSION: an id or a unique start of one
  agent-hiccups show SESSION --around [N]   the same with N transcript records before and after each line (default 3, at most 20)
  agent-hiccups done SESSION... [--fp A9,C7]   mark audited (an id or a unique start of one, 4 characters or more); --fp: triggers that fired on intended work
  agent-hiccups said SESSION|TITLE WORDS [--full]   one session: typed prompts, question answers, permission clicks, with times
  agent-hiccups triggers                    each trigger: threshold, sessions hit, false alarms, NOISY or DEAD
  agent-hiccups record                      hook mode: read one hook event on stdin, append it (no output)

Reads ~/.claude/projects/*/*.jsonl ($CLAUDE_CONFIG_DIR wins). Makes no model call. Details stay on this
server in ~/.local/state/agent-stack/hiccups ($XDG_STATE_HOME wins). Thresholds: AGENT_HICCUP_<ID>=<n>.
Scope of /retro: every session the owner still sees in Claude Code, in every repo (hiccup_list.py). Smaller: AGENT_RETRO_SESSIONS=<n> (per run, flagged first) and AGENT_RETRO_DAYS=<n> in the env block of ~/.claude/settings.json; --limit and --days win for one call.
Procedure: ~/.claude/skills/lesson/hiccups.md (read by /retro).
"""
import argparse, datetime, glob, hashlib, json, os, re, sys, time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import hiccup_list as hl  # noqa: E402
import hiccup_rules as hr  # noqa: E402
from clean_git import CURRENT  # noqa: E402
from hiccup_list import repo_root  # noqa: E402

HOME = os.path.expanduser("~")
CLAUDE = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(HOME, ".claude")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "agent-stack/hiccups")
PROBE = re.compile(r"claude-\d+-.*-scratchpad(-|$)")   # folders of sessions started in a scratchpad to try a hook or tool: no real work
KEEP_AUDITED, KEEP_ROWS, OPEN_S, LIVE_DAYS, SHOW_CAP = 8, 200, 600, 30, 40_000
LIVE_KEYS = ("hook_event_name", "notification_type", "error", "error_details", "tool_name", "tool_use_id", "reason", "trigger")


def scope(value, env):
    """A whole number over 0, or 0 for no limit ("all", empty, 0). Anything else stops: never audit less by a typo."""
    v = str(value if value is not None else os.environ.get(env, "")).strip().lower()
    if v in ("", "all", "0"):
        return 0
    return int(v) if v.isdigit() else sys.exit(f"agent-hiccups: '{v}' is not a number or 'all' (option or {env})")


def slug(cwd):
    if not cwd:
        return "unknown"
    root = repo_root(os.path.realpath(cwd) if os.path.exists(cwd) else cwd)
    return f"{os.path.basename(root) or 'root'}-{hashlib.sha1(root.encode()).hexdigest()[:6]}"


def jload(path, default):
    try:
        with open(path) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return default


def jsave(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as fh:
        json.dump(data, fh, indent=1)
    os.replace(tmp, path)


def record():
    try:
        e = json.load(sys.stdin)
        sid = "".join(ch for ch in str(e.get("session_id", "")) if ch.isalnum() or ch in "-_") or "unknown"
        row = {k: hr.clean(e[k], 300) for k in LIVE_KEYS if e.get(k) is not None}
        row["ts"] = time.time()
        os.makedirs(os.path.join(STATE, "live"), exist_ok=True)
        with open(os.path.join(STATE, "live", sid + ".jsonl"), "a") as fh:
            fh.write(json.dumps(row) + "\n")
    except Exception:  # a hook must never break the session
        pass
    return 0


def live(sid):
    rows = []
    try:
        with open(os.path.join(STATE, "live", f"{sid}.jsonl")) as fh:
            for line in fh:
                try:
                    rows.append(json.loads(line))
                except ValueError:
                    pass
    except OSError:
        pass
    return rows


def inside(path, root):
    path, root = os.path.realpath(path), os.path.realpath(root)
    return path == root or path.startswith(root.rstrip("/") + "/")


def peek_cwd(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            try:
                cwd = json.loads(line).get("cwd")
            except (ValueError, AttributeError):
                continue
            if cwd:
                return cwd
    return ""


def scan(days, project):
    cutoff, done = time.time() - days * 86400 if days else 0, {}
    files = [f for f in glob.glob(os.path.join(CLAUDE, "projects", "*", "*.jsonl")) if not PROBE.search(os.path.basename(os.path.dirname(f)))]
    old, spots = {}, {}   # sid -> (index, row), sid -> every index that has it: keeps the audit when a session moves to another index (a linked worktree outside the repo)
    for s, idx in indexes():
        for sid, r in idx.items():
            spots.setdefault(sid, set()).add(s)
            if sid not in old or r.get("audited") and not old[sid][1].get("audited"):
                old[sid] = (s, r)
    for f in files:
        mt = os.path.getmtime(f)
        if mt < cutoff:
            continue
        sid, cwd = os.path.basename(f)[:-6], peek_cwd(f)
        row = old.get(sid, ("", {}))[1]
        root = repo_root(cwd) if cwd else ""
        if cwd and not os.path.isdir(cwd) and os.path.isdir(row.get("repo") or ""):
            root = row["repo"]   # its worktree is gone: stay with the repo it was in
        if project and not (cwd and (inside(cwd, project) or inside(root, project))):
            continue
        s = slug(root)
        idx, lp = done.setdefault(s, jload(os.path.join(STATE, s, "index.json"), {})), os.path.join(STATE, "live", sid + ".jsonl")
        lmt = os.path.getmtime(lp) if os.path.exists(lp) else 0
        if row.get("audited") and not (row.get("audited_end") or row.get("audited_on")):
            row = dict(row, audited=False)   # an older kit kept the mark when the session went on: audit it again
        same = sid in idx and row.get("mtime") == mt
        about = {k: row[k] for k in ("app", "cwd", "titles")} if same and "app" in row else hl.facts(f)
        if same and row.get("lmtime", 0) == lmt and row.get("rules") == hr.RULES:
            idx[sid] = row
        else:
            a = hr.analyse(f, live(sid))
            a["repo"], end, seen = root, a["metrics"]["end"], row.get("audited_end") or row.get("end") or 0
            jsave(os.path.join(STATE, s, sid + ".json"), a)
            idx[sid] = {"mtime": mt, "lmtime": lmt, "rules": hr.RULES, "end": end, "ids": sorted({x["id"] for x in a["findings"]}),
                        "audited": False, "fp": row.get("fp", []), "repo": root}
            if row.get("audited") and (same or (end or 0) <= seen):   # else it went on after its audit: audit it again
                idx[sid].update(audited=True, audited_on=row.get("audited_on", ""), audited_end=seen)
        idx[sid].update(about)
        for t in spots.get(sid, set()) - {s}:   # one row per session
            done.setdefault(t, jload(os.path.join(STATE, t, "index.json"), {})).pop(sid, None)
            stale = os.path.join(STATE, t, sid + ".json")
            os.path.exists(stale) and os.remove(stale)
    here = {os.path.basename(f)[:-6] for f in files}
    for s, idx in done.items():
        prune(s, idx, here)
        for sid, r in jload(os.path.join(STATE, s, "index.json"), {}).items():   # a `done` during this scan is kept
            if sid in idx and r.get("audited") and (idx[sid].get("end") or 0) <= (r.get("audited_end") or 0):
                idx[sid].update({k: r[k] for k in ("audited", "audited_on", "audited_end", "fp") if k in r})
        jsave(os.path.join(STATE, s, "index.json"), idx)
    for f in glob.glob(os.path.join(STATE, "live", "*.jsonl")):
        if os.path.getmtime(f) < time.time() - LIVE_DAYS * 86400:
            os.remove(f)
    return done


def prune(s, idx, here):
    audited = sorted((r.get("end") or 0, k) for k, r in idx.items() if r.get("audited"))
    for _, k in audited[:-KEEP_AUDITED]:
        p = os.path.join(STATE, s, k + ".json")
        os.path.exists(p) and os.remove(p)
    for k in [k for _, k in audited if k not in here][:max(0, len(idx) - KEEP_ROWS)]:
        idx.pop(k, None)   # never while the transcript is still there: it would come back as not audited


def indexes():
    for p in sorted(glob.glob(os.path.join(STATE, "*", "index.json"))):
        yield os.path.basename(os.path.dirname(p)), jload(p, {})


def mine(r, project):
    repo = r.get("repo") or ""
    return not project or bool(repo) and inside(repo, project)


def pending(project, days=0):
    rows, now, entries = [], time.time(), hl.load()
    for s, idx in indexes():
        for k, r in idx.items():
            age = now - r.get("mtime", 0)
            if not r.get("audited") and age > OPEN_S and (not days or age < days * 86400) and mine(r, project) \
                    and glob.glob(os.path.join(CLAUDE, "projects", "*", k + ".jsonl")):   # only sessions that still exist
                rows.append((0 if r.get("ids") else 1, -(r.get("end") or 0), s, k, dict(r, state=hl.state(k, r, entries))))
    return sorted(rows, key=lambda x: x[:4])


def when(t):
    return datetime.datetime.fromtimestamp(t).strftime("%Y-%m-%d %H:%M") if t else "?"


def find(sid):
    for s, idx in indexes():
        if sid in idx:
            return s, idx
    return None, None


def starts(cmd, sid):
    """The one id that is sid or starts with it; sid when none does; "" after listing several."""
    ids = {k for _, idx in indexes() for k in idx if k.startswith(sid)}
    if sid in ids or not ids:
        return sid
    if len(ids) > 1:
        print(f"agent-hiccups {cmd}: {len(ids)} sessions match {sid!r}" + "".join("\n  " + k for k in sorted(ids)))
        return ""
    if cmd == "done" and len(sid) < 4:
        print(f"agent-hiccups done: {sid!r} is too short, give at least 4 characters of the id")
        return ""
    return ids.pop()


def show(sid, as_json, near=None):
    if sid and not (sid := starts("show", sid)):
        return 1
    s, idx = find(sid)
    a = jload(os.path.join(STATE, s, sid + ".json"), None) if s else None
    if not a:
        print(f"agent-hiccups: no details for {sid} (run scan; audited details older than the newest {KEEP_AUDITED} are pruned)")
        return 1
    if as_json:
        print(json.dumps(a, indent=1))
        return 0
    m = a["metrics"]
    print(f"session {sid}  repo {a.get('repo') or '?'}\ntranscript {a['transcript']} (+{a['subagents']} subagent files)")
    print(f"wall {m['wall_s'] // 60} min, active {m['active_s'] // 60} min, first edit after {m['first_edit_s']} s, "
          f"main calls {m['calls']}, agent calls {m['agent_calls']}, tokens read {m['tokens']}")
    if not a["findings"]:
        print("no trigger fired: review only (hiccups.md part 3)")
    if near:
        if os.path.exists(a["transcript"]) and os.path.getmtime(a["transcript"]) != idx[sid].get("mtime"):
            print("(the transcript changed after the scan: line numbers can be off, run scan again)")
        hl.around(a["transcript"], a["findings"], near)
    if out := "\n".join(hl.lines(a["findings"], SHOW_CAP)):
        print(out.encode(errors="replace").decode())
    return 0


def done(ids, fp):
    bad = 0
    for sid in ids:
        if sid and not (sid := starts("done", sid)):
            bad = 1
            continue
        # a session from a removed worktree sits under two slugs: mark it in every index
        hits = [(s, idx) for s, idx in indexes() if sid in idx]
        if not hits:
            print(f"agent-hiccups: unknown session {sid}")
            bad = 1
            continue
        for s, idx in hits:
            idx[sid].update(audited=True, audited_on=str(datetime.date.today()), audited_end=idx[sid].get("end"), fp=sorted(set(idx[sid].get("fp", []) + fp)))
            jsave(os.path.join(STATE, s, "index.json"), idx)
        print(f"audited: {sid}" + (f" (false alarms: {','.join(fp)})" if fp else ""))
    return bad


def triggers():
    hits, fps, last, rows = {}, {}, {}, {}
    for _, idx in indexes():
        for sid, r in idx.items():  # a session from a removed worktree sits under two slugs: count it once
            m = rows.setdefault(sid, {"ids": set(), "fp": set(), "end": 0})
            m["ids"].update(r.get("ids", [])); m["fp"].update(r.get("fp", []))
            m["end"] = max(m["end"], r.get("end") or 0)
    n = len(rows)
    for m in rows.values():
        for t in m["ids"]:
            hits[t] = hits.get(t, 0) + 1
            last[t] = max(last.get(t, 0), m["end"])
        for t in m["fp"]:
            fps[t] = fps.get(t, 0) + 1
    print(f"{'ID':4} {'LIMIT':>5} {'HOME':4} {'HIT':>4} {'FP':>3}  {'LAST':16}  NAME  ({n} sessions indexed)")
    for t, (d, home, name) in hr.TRIGGERS.items():
        h, f = hits.get(t, 0), fps.get(t, 0)
        flag = " NOISY" if h >= 4 and f * 2 >= h else " DEAD" if h == 0 and n >= 20 else ""
        print(f"{t:4} {hr.limit(t):>5} {home:4} {h:>4} {f:>3}  {when(last.get(t)):16}  {name}{flag}")
    return 0


def main():
    ap = argparse.ArgumentParser(prog="agent-hiccups", description=__doc__.split("\n")[0])
    ap.add_argument("cmd", choices=["scan", "pending", "listed", "show", "done", "triggers", "record", "said"])
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--days", help="only sessions changed in the last N days (default AGENT_RETRO_DAYS, else all)")
    ap.add_argument("--limit", help="pending: at most N sessions (default AGENT_RETRO_SESSIONS, else all)")
    ap.add_argument("--project")
    ap.add_argument("--count", action="store_true")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--archived", action="store_true", help="listed: the list was asked with include_archived (agent-clean --orphans needs it)")
    ap.add_argument("--fp", default="")
    ap.add_argument("--full", action="store_true", help="said: whole prompts, not the first 300 characters")
    ap.add_argument("--around", nargs="?", const=3, type=int, choices=range(1, 21), metavar="N",
                    help="show: N transcript records before and after each evidence line (default 3, at most 20; not with --json)")
    o = ap.parse_intermixed_args()  # `listed --archived FILE`: older Pythons leave FILE over after an empty ids
    if o.cmd == "record":
        return record()
    if o.cmd == "said":
        return hl.said(glob.glob(os.path.join(CLAUDE, "projects", "*", "*.jsonl")), " ".join(o.ids), o.full) if o.ids else ap.error("said needs SESSION or title words")
    proj = os.path.realpath(o.project) if o.project else None
    if o.cmd == "scan":
        for s, idx in scan(scope(o.days, "AGENT_RETRO_DAYS"), proj).items():
            print(f"{s}: {len(idx)} sessions indexed, {sum(1 for r in idx.values() if r['ids'])} flagged, "
                  f"{sum(1 for r in idx.values() if not r.get('audited'))} not audited")
        return 0
    if o.cmd == "pending":
        found, limit = pending(proj, scope(o.days, "AGENT_RETRO_DAYS")), scope(o.limit, "AGENT_RETRO_SESSIONS")
        unknown = sum(1 for r in found if r[4]["state"] == "unknown")   # counted, so the owner is told; not listed
        rows = [r for r in found if r[4]["state"] in hl.VISIBLE]
        total, rows = len(rows), rows if o.count or not limit else rows[:limit]
        if o.count:
            print(len(rows) + unknown)
        elif o.json:
            print(json.dumps([dict(r, session=k, slug=s) for _, _, s, k, r in rows], indent=1))
        else:
            print("\n".join(f"{k}  {when(r.get('end'))}  {','.join(r.get('ids')) or 'no trigger'}  {s}" for _, _, s, k, r in rows)
                  or "no session waiting for audit")
            if len(rows) < total:
                print(f"{len(rows)} of {total} shown: limit {limit} (--limit all shows every session)")
            for st in ("archived", "headless", "unknown"):
                if n := sum(1 for r in found if r[4]["state"] == st):
                    print(f"left out: {n}, {hl.WHY[st]}")
        return 0
    if o.cmd == "listed":
        at = time.time()
        try:
            if o.ids:
                with (sys.stdin if o.ids == ["-"] else open(o.ids[0], encoding="utf-8")) as fh:
                    got = hl.save(fh.read(), o.archived)
            else:
                got, at = hl.listed(glob.glob(os.path.join(CLAUDE, "projects", "*", glob.escape(CURRENT) + ".jsonl")), o.archived)
        except (OSError, ValueError) as e:
            sys.exit(f"agent-hiccups: {'not a session list: ' if o.ids else ''}{e}")
        print(f"session list kept for {round((hl.FRESH_S - time.time() + at) / 60)} min: {len(got)} sessions, {sum(e['isArchived'] for e in got)} archived")
        return 0
    if o.cmd == "show":
        return show(o.ids[0], o.json, o.around) if o.ids else ap.error("show needs SESSION")
    if o.cmd == "done":
        return done(o.ids, [x for x in o.fp.split(",") if x in hr.TRIGGERS]) if o.ids else ap.error("done needs SESSION")
    return triggers()


if __name__ == "__main__":
    sys.exit(main())
