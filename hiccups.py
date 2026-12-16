#!/usr/bin/env python3
"""agent-hiccups: find hiccups (errors, loops, waits, owner corrections) in Claude Code sessions, for /retro.

  agent-hiccups scan [--days 14] [--project PATH]   analyse new or changed sessions, save details
  agent-hiccups pending [--project PATH] [--count] [--json]   sessions not audited yet (flagged first)
  agent-hiccups show SESSION [--json]       findings, time lost, tokens, transcript lines to read
  agent-hiccups done SESSION... [--fp A9,C7]   mark audited; --fp: triggers that fired on intended work
  agent-hiccups triggers                    each trigger: threshold, sessions hit, false alarms, NOISY or DEAD
  agent-hiccups record                      hook mode: read one hook event on stdin, append it (no output)

Reads ~/.claude/projects/*/*.jsonl ($CLAUDE_CONFIG_DIR wins). Makes no model call. Details stay on this
server in ~/.local/state/agent-stack/hiccups ($XDG_STATE_HOME wins). Thresholds: AGENT_HICCUP_<ID>=<n>.
Procedure: ~/.claude/skills/lesson/hiccups.md (read by /retro).
"""
import argparse, datetime, glob, hashlib, json, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import hiccup_rules as hr  # noqa: E402

HOME = os.path.expanduser("~")
CLAUDE = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(HOME, ".claude")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "agent-stack/hiccups")
KEEP_AUDITED, KEEP_ROWS, OPEN_S, LIVE_DAYS = 8, 200, 600, 30
LIVE_KEYS = ("hook_event_name", "notification_type", "error", "error_details", "tool_name", "reason", "trigger")


def repo_root(cwd):
    d = cwd
    while d and d != os.path.dirname(d):
        if os.path.exists(os.path.join(d, ".git")):
            return d
        d = os.path.dirname(d)
    return cwd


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
    cutoff, done = time.time() - days * 86400, {}
    for f in glob.glob(os.path.join(CLAUDE, "projects", "*", "*.jsonl")):
        mt = os.path.getmtime(f)
        if mt < cutoff:
            continue
        sid, cwd = os.path.basename(f)[:-6], peek_cwd(f)
        if project and not (cwd and inside(cwd, project)):
            continue
        s = slug(cwd)
        idx = done.setdefault(s, jload(os.path.join(STATE, s, "index.json"), {}))
        row, lp = idx.get(sid, {}), os.path.join(STATE, "live", sid + ".jsonl")
        lmt = os.path.getmtime(lp) if os.path.exists(lp) else 0
        if row.get("mtime") == mt and row.get("lmtime", 0) == lmt:
            continue
        a = hr.analyse(f, live(sid))
        a["repo"] = repo_root(cwd) if cwd else ""
        jsave(os.path.join(STATE, s, sid + ".json"), a)
        idx[sid] = {"mtime": mt, "lmtime": lmt, "end": a["metrics"]["end"], "ids": sorted({x["id"] for x in a["findings"]}),
                    "audited": row.get("audited", False), "fp": row.get("fp", []), "repo": a["repo"]}
    for s, idx in done.items():
        prune(s, idx)
        jsave(os.path.join(STATE, s, "index.json"), idx)
    for f in glob.glob(os.path.join(STATE, "live", "*.jsonl")):
        if os.path.getmtime(f) < time.time() - LIVE_DAYS * 86400:
            os.remove(f)
    return done


def prune(s, idx):
    audited = sorted((r.get("end") or 0, k) for k, r in idx.items() if r.get("audited"))
    for _, k in audited[:-KEEP_AUDITED]:
        p = os.path.join(STATE, s, k + ".json")
        os.path.exists(p) and os.remove(p)
    for _, k in audited[:max(0, len(idx) - KEEP_ROWS)]:
        idx.pop(k, None)


def indexes():
    for p in sorted(glob.glob(os.path.join(STATE, "*", "index.json"))):
        yield os.path.basename(os.path.dirname(p)), jload(p, {})


def mine(r, project):
    repo = r.get("repo") or ""
    return not project or bool(repo) and (inside(repo, project) or inside(project, repo))


def pending(project):
    rows, now = [], time.time()
    for s, idx in indexes():
        for k, r in idx.items():
            if not r.get("audited") and now - r.get("mtime", 0) > OPEN_S and mine(r, project):
                rows.append((0 if r.get("ids") else 1, -(r.get("end") or 0), s, k, r))
    return sorted(rows)


def when(t):
    return datetime.datetime.fromtimestamp(t).strftime("%Y-%m-%d %H:%M") if t else "?"


def find(sid):
    for s, idx in indexes():
        if sid in idx:
            return s, idx
    return None, None


def show(sid, as_json):
    s, _ = find(sid)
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
    for f in a["findings"]:
        print(f"\n{f['id']} {f['name']} x{f['count']} [{f['home']}] time {f['seconds']} s, tokens {f['tokens']} {f['note']}")
        for e in f["evidence"]:
            print(f"  {e['file']}:{e['line']}  {e['text']}")
    return 0


def done(ids, fp):
    bad = 0
    for sid in ids:
        # a session from a removed worktree sits under two slugs: mark it in every index
        hits = [(s, idx) for s, idx in indexes() if sid in idx]
        if not hits:
            print(f"agent-hiccups: unknown session {sid}")
            bad = 1
            continue
        for s, idx in hits:
            idx[sid].update(audited=True, audited_on=str(datetime.date.today()), fp=sorted(set(idx[sid].get("fp", []) + fp)))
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
    ap.add_argument("cmd", choices=["scan", "pending", "show", "done", "triggers", "record"])
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--days", type=int, default=14)
    ap.add_argument("--project")
    ap.add_argument("--count", action="store_true")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--fp", default="")
    o = ap.parse_args()
    if o.cmd == "record":
        return record()
    proj = os.path.realpath(o.project) if o.project else None
    if o.cmd == "scan":
        for s, idx in scan(o.days, proj).items():
            print(f"{s}: {len(idx)} sessions indexed, {sum(1 for r in idx.values() if r['ids'])} flagged, "
                  f"{sum(1 for r in idx.values() if not r.get('audited'))} not audited")
        return 0
    if o.cmd == "pending":
        rows = pending(proj)
        if o.count:
            print(len(rows))
        elif o.json:
            print(json.dumps([dict(r, session=k, slug=s) for _, _, s, k, r in rows], indent=1))
        else:
            print("\n".join(f"{k}  {when(r.get('end'))}  {','.join(r.get('ids')) or 'no trigger'}  {s}" for _, _, s, k, r in rows)
                  or "no session waiting for audit")
        return 0
    if o.cmd == "show":
        return show(o.ids[0], o.json) if o.ids else ap.error("show needs SESSION")
    if o.cmd == "done":
        return done(o.ids, [x for x in o.fp.split(",") if x in hr.TRIGGERS]) if o.ids else ap.error("done needs SESSION")
    return triggers()


if __name__ == "__main__":
    sys.exit(main())
