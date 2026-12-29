#!/usr/bin/env python3
"""agent-clean: after /retro, delete finished sessions and the branches they left behind (decision 46).

  agent-clean sessions [ID...] [--project PATH] [--yes]   plan, or with --yes delete, the named audited sessions (all repos)
  agent-clean sessions --orphans [--days N] [--yes]       Desktop transcripts older than N days (14) that the app no longer lists
                                                          (first list all sessions in the app, archived ones too, no filter, high limit; then `agent-hiccups listed`)
  agent-clean branches [NAME...] [--repo PATH] [--yes]    classify the branches those sessions used; --yes removes MERGED
  agent-clean branches --drop NAME... [--repo PATH] --yes remove an unmerged branch nobody needs (a backup ref is kept)

ID: the full id, or a start of it (4 characters or more) that no other session has.
A session whose last TODO section is not empty stays, its rows are printed; --open-saved FILE deletes it when FILE holds the
rows and the session id (or its first 8 characters).
No --yes: nothing changes. A deleted transcript cannot be restored; its branch list is saved first, for `branches`.
No NAME and no --repo: every repo with saved branches of deleted sessions, the current session's branches, and lessons/*
in the kit clone. Only sessions the owner still sees in Claude Code are deleted: hiccup_list.py decides.
Every removed branch is logged with its commit in ~/.local/state/agent-stack/clean/removed.log.
Procedure: ~/.claude/skills/lesson/cleanup.md (read by /retro).
"""
import argparse, datetime, glob, json, os, re, shutil, sys, time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import clean_git as cg  # noqa: E402
import clean_todo as ct  # noqa: E402
import hiccup_list as hl  # noqa: E402
import hiccup_rules as hr  # noqa: E402
from clean_git import CURRENT, HOME, PROTECTED, Repo, belongs, main_checkout, run  # noqa: E402

CLAUDE = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(HOME, ".claude")
ROOT = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "agent-stack")
STATE, SAVED = os.path.join(ROOT, "clean"), os.path.join(ROOT, "clean", "branches.json")
OPEN_S = 600
PER_SESSION = ("file-history", "tasks", "debug", "session-env", "image-cache", "uploads", "dev-mods")
USES = re.compile(r"\bgit\b[^\n;&|]*?\b(?:switch\s+(?:-c|-C|--create)|checkout\s+-[bB]|worktree\s+add|push)\b([^\n;&|]*)")


def jload(p, default):
    try:
        with open(p, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return default


def save_branches(repo, names):
    d = jload(SAVED, {})
    d[repo] = sorted(names)
    os.makedirs(STATE, exist_ok=True)
    with open(SAVED + ".tmp", "w", encoding="utf-8") as fh:
        json.dump({k: v for k, v in d.items() if v}, fh, indent=1)
    os.replace(SAVED + ".tmp", SAVED)


def log(*cols):
    os.makedirs(STATE, exist_ok=True)
    with open(os.path.join(STATE, "removed.log"), "a", encoding="utf-8") as fh:
        fh.write("\t".join((datetime.datetime.now().isoformat(timespec="seconds"),) + cols) + "\n")


def transcripts(sid):
    return glob.glob(os.path.join(CLAUDE, "projects", "*", sid + ".jsonl"))


def used_branches(sid, repo):
    """Branches of this repo a session (and its subagents) worked on: gitBranch, and git commands that create or push."""
    names, have, mine = set(), repo.names(), {}
    files = transcripts(sid)
    for f in list(files):
        files += glob.glob(os.path.join(f[:-6], "**", "*.jsonl"), recursive=True)
    for f in files:
        with open(f, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                try:
                    d = json.loads(line)
                    cwd = d.get("cwd") or ""
                except (ValueError, AttributeError):
                    continue
                if cwd not in mine:
                    mine[cwd] = belongs(cwd, repo)
                if not mine[cwd]:
                    continue
                names.add(d.get("gitBranch"))
                msg = d.get("message")
                for c in (msg.get("content") if isinstance(msg, dict) and isinstance(msg.get("content"), list) else []):
                    cmd = c.get("input", {}).get("command") if isinstance(c, dict) and c.get("name") == "Bash" else None
                    for m in USES.finditer(cmd if isinstance(cmd, str) else ""):
                        for t in m.group(1).split():
                            names.add(re.sub(r"^(refs/heads/|origin/)", "", t.strip("'\"+").split(":")[-1]))
    return names & have


def audited():
    rows = {}
    for p in glob.glob(os.path.join(ROOT, "hiccups", "*", "index.json")):
        for sid, r in jload(p, {}).items():
            if sid not in rows or r.get("mtime", 0) > rows[sid].get("mtime", 0):
                rows[sid] = r
    return rows


def why_keep(sid, row, known, procs, entries):
    files = transcripts(sid)
    if not files:
        return "no transcript (already deleted)" if row else "unknown id"
    mt = max(os.path.getmtime(f) for f in files)
    agents = [g for f in files for g in glob.glob(os.path.join(f[:-6], "**", "*.jsonl"), recursive=True)]
    if sid == CURRENT:
        return "this session: the next /retro deletes it"
    if not row.get("audited") or not (row.get("audited_end") or row.get("audited_on")):
        return "not audited by /retro"
    if mt > row.get("mtime", 0) + 1:
        # bookkeeping lines (api-request-route, cost-state) move the mtime only: count the last conversation record, as /retro does
        end, seen = hr.analyse(files[0])["metrics"]["end"], row.get("audited_end") or row.get("end") or 0
        if end is None or end > seen:
            return "changed after its audit: the next /retro audits it again"
        mt = row.get("mtime", mt)
    if time.time() - max([mt] + [os.path.getmtime(g) for g in agents]) < OPEN_S:
        return "changed in the last 10 minutes"
    if any(a.get("sessionId") == sid and cg.alive(a) for a in known) or any(cg.resumes(p[2], sid) for p in procs):
        return "still open"
    if any(p[3] == sid for p in procs):
        return "a program it started still runs"
    st = hl.state(sid, row, entries)
    if st != "visible":
        return hl.WHY[st]
    return ""


def paths(sid):
    """Everything a delete of this session removes."""
    gone = [p for pat in (sid, sid + ".jsonl", sid + ".jsonl.superseded-*", sid + ".orphaned-*.jsonl")
            for p in glob.glob(os.path.join(CLAUDE, "projects", "*", pat))]
    gone += [os.path.join(CLAUDE, d, sid + x) for d in PER_SESSION for x in ("", ".txt", ".json")]
    return gone + [os.path.join(ROOT, "hiccups", "live", sid + ".jsonl")]


def saved_text(o, sids, known):
    """Text of the --open-saved file, None without the flag. Refuses a file that goes away with one of these sessions."""
    if o.open_saved is None:
        return None
    trees = [a["cwd"] for a in known if a.get("id") and a.get("sessionId") in sids and os.path.isfile(os.path.join(a.get("cwd") or "", ".git"))]
    text, bad = ct.read_saved(o.open_saved, [p for s in sids for p in paths(s)] + trees)   # trees: 'claude rm' drops a linked worktree
    if bad:
        sys.exit(f"agent-clean: --open-saved {o.open_saved}: {bad}: nothing changed")
    return text


def delete_session(sid, known):
    for a in known:   # finished background session: Claude Code drops its row and its clean worktree
        if a.get("sessionId") == sid and a.get("id"):
            rc, out, err = run("claude", "rm", str(a["id"]), cwd=HOME)
            if rc:
                return "claude rm refused: " + ((err or out).splitlines() or ["no reason given"])[0]
    for p in paths(sid):
        try:
            shutil.rmtree(p) if os.path.isdir(p) and not os.path.islink(p) else os.remove(p)
        except FileNotFoundError:
            pass
        except OSError as e:
            return f"could not delete {p}: {e.strerror}"
    return ""


def branches_of(sid, folder, repos):
    """(why it stays or '', repo, branches the session used). repos: one fetch per repo."""
    if not os.path.isdir(folder or "/nonexistent"):
        return "its folder is gone, so its branches are unknown", None, []
    root = main_checkout(folder)
    if not root:   # not in a git repo, so it left no branches
        return "", None, []
    try:
        repo = repos[root] = repos.get(root) or Repo(root)
        return "", repo, sorted(used_branches(sid, repo))
    except SystemExit as e:
        return str(e).replace("agent-clean: ", ""), None, []


def save_and_delete(sid, repo, used, known):
    if used:
        save_branches(repo.path, set(jload(SAVED, {}).get(repo.path, [])) | set(used))   # first: the transcript is the only source
    return delete_session(sid, known)


def size(sid, files):
    return sum(os.path.getsize(f) for f in files) + sum(os.path.getsize(os.path.join(d, n)) for f in files for d, _, ns in os.walk(f[:-6]) for n in ns)


def orphans(o):
    """Desktop transcripts older than --days that no session list from the app names. Never the running session."""
    if o.names or o.project:
        sys.exit("agent-clean: --orphans takes no ids and no --project")
    if not hl.load() or not hl.has_archived():
        sys.exit("agent-clean: --orphans needs a session list from the last hour that includes archived sessions: list them all in the app (archived ones too, no filter, high limit), then run agent-hiccups listed: nothing changed")
    known, procs, entries, old = cg.agents(), cg.processes(), hl.load(), time.time() - o.days * 86400
    if not any(0 < hl.stamp(e.get("lastActivityAt")) < old for e in entries):   # else sessions past the list's end look gone
        sys.exit(f"agent-clean: the session list has no session older than {o.days} days, so it may end before the old ones: list again with a higher limit, nothing changed")
    if known is None:
        sys.exit("agent-clean: 'claude agents --json --all' failed, so open sessions are unknown: nothing deleted")
    first = min(t for e in entries if (t := hl.stamp(e.get("lastActivityAt"))) > 0)
    print("note: the list only covers sessions of the connection it came from")
    n, total, repos, files = 0, 0, {}, sorted(glob.glob(os.path.join(CLAUDE, "projects", "*", "*.jsonl")))
    saved = saved_text(o, {os.path.basename(f)[:-6] for f in files}, known)
    for f in files:
        sid = os.path.basename(f)[:-6]
        try:
            if os.path.getmtime(f) > old or sid == CURRENT or any(a.get("sessionId") == sid and cg.alive(a) for a in known) \
                    or any(cg.resumes(p[2], sid) or p[3] == sid for p in procs):
                continue
            row = {**hl.facts(f), "end": max([hl.stamp(d.get("timestamp")) for d in hl.records(f)] or [0])}
        except FileNotFoundError:   # removed while this runs
            continue
        except OSError:
            print(f"KEEP     {sid}  cannot read transcript")
            continue
        if not row["app"].startswith("claude-desktop") or hl.match(sid, row, entries, loose=True)[0]:
            continue
        why = "older than every session in the list, which may end before it" if row["end"] < first else \
            "no title, a listed session shares its folder" if not row["titles"] and any(hl.related(e["cwd"], row["cwd"]) for e in entries) else ""
        try:
            why, repo, used = (why, None, []) if why else branches_of(sid, row["cwd"], repos)
            todo = [] if why else ct.open_rows(transcripts(sid))
        except OSError:
            why, todo = "cannot read transcript", []
        why = why or ct.unsaved(todo, sid, saved)
        if not why:
            n, total = n + 1, total + size(sid, [f])
        if not why and o.yes:
            why = save_and_delete(sid, repo, used, known)
            if not why:
                log("session", repo.path if repo else "-", sid, ",".join(used) or "orphan")
        print("\n         ".join([f"KEEP     {sid}  {why}" if why else f"{'DELETED' if o.yes else 'DELETE':8} {sid}"] + todo))
    print(f"{n} orphan sessions older than {o.days} days, {total / 1e6:.1f} MB" + ("" if o.yes else " (--yes deletes them)"))
    return 0


def sessions(o):
    if o.orphans:
        return orphans(o)
    if bad := [i for i in o.names if not re.fullmatch(hl.SESSION_ID, i)]:
        sys.exit(f"agent-clean: not a session id: {bad[0]}")
    if o.yes and not o.names:
        sys.exit("agent-clean: --yes needs the ids of the finished sessions (run it without --yes to list them)")
    rows, known, procs = audited(), cg.agents(), cg.processes()
    if known is None:
        sys.exit("agent-clean: 'claude agents --json --all' failed, so open sessions are unknown: nothing deleted")
    only, repos, entries = Repo(o.project) if o.project else None, {}, hl.load()
    ids, rc = cg.full_ids(o.names, [CURRENT, *(a.get("sessionId") for a in known)], os.path.join(CLAUDE, "projects"))
    ids = ids if o.names else sorted(k for k, r in rows.items() if r.get("audited") and transcripts(k) and (not only or belongs(r.get("repo"), only)))
    saved = saved_text(o, set(ids), known)
    for sid in ids:
        row, repo, used = rows.get(sid, {}), None, []
        try:
            keep = why_keep(sid, row, known, procs, entries)
            if not keep and only and not belongs(row.get("repo"), only):
                keep = "belongs to another repo"
            if not keep:
                keep, repo, used = branches_of(sid, row.get("repo"), repos)
            todo = ct.open_rows(transcripts(sid)) if keep in ("", "still open") else []   # still open: the app's own delete comes next
        except OSError:
            keep, todo = "cannot read transcript", []
        keep = keep or ct.unsaved(todo, sid, saved)
        if not keep and o.yes:
            keep = save_and_delete(sid, repo, used, known)
            if not keep:
                log("session", repo.path if repo else row.get("repo") or "-", sid, ",".join(used) or "-")
        rc |= bool(keep and o.names)
        word = "KEEP" if keep else "DELETED" if o.yes else "DELETE"
        print(f"{word:8} {sid}  {keep or (os.path.basename(row.get('repo') or '') or '-') + ', branches: ' + (', '.join(used) or 'none')}", *todo, sep="\n         ")
    if not ids and not o.names:
        print("no audited session to delete")
    return rc


def branches(o):
    if o.repo or o.names or o.drop:
        return repo_branches(o, o.repo or ".")
    kit, rc = hl.jload_text(os.path.join(CLAUDE, "agent-stack", "kit-path")), 0
    for path in sorted({p for p in [main_checkout("."), main_checkout(kit) if kit else "", *jload(SAVED, {})] if p}):
        print(f"== {path}")
        try:
            rc |= repo_branches(o, path)
        except SystemExit as e:
            print(e)
            rc = 1
    return rc


def repo_branches(o, path):
    repo = Repo(path)
    saved = set(jload(SAVED, {}).get(repo.path, []))
    names = set(o.names or o.drop or saved)
    if not o.names and not o.drop:
        if CURRENT:
            names |= used_branches(CURRENT, repo)
        kit = hl.jload_text(os.path.join(CLAUDE, "agent-stack", "kit-path"))
        if kit and os.path.realpath(kit) == repo.path:
            names |= set(repo.git("for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads/lessons")[1].split())
    known, procs, me, left = cg.agents(), cg.processes(), cg.ancestors(), 0
    for n in sorted(names):
        tips = repo.tips(n)
        if not tips:
            word, why = "GONE", ""
        elif n == repo.default or PROTECTED.match(n):
            word, why = "KEEP", "protected name"
        elif o.drop or all(repo.landed(n, t) for t in tips.values()):
            why = cg.blocked(repo, n, tips, known, procs) or (cg.remove(repo, n, tips, bool(o.drop), log) if o.yes else "")
            word = "KEEP" if why else ("DROP" if o.drop else "MERGED") if not o.yes else "REMOVED"
            why = why or "+".join(tips) + " " + " ".join(sorted({t[:12] for t in tips.values()}))
        else:
            ahead = max(int(repo.git("rev-list", "--count", f"{repo.base}..{t}")[1] or 0) for t in tips.values())
            wt, is_main = repo.worktree(n)
            if why := cg.in_use(repo, wt, is_main, known, procs, me) if wt and os.path.isdir(wt) else "":
                word, why = "KEEP", f"not merged, and {why}"
            else:
                word, why = "LEFTOVER", f"{ahead} commit(s) not in {repo.default} ({'+'.join(tips)}): land it, or --drop it"
        left += word in ("LEFTOVER", "KEEP")
        if word in ("GONE", "REMOVED") or (word == "KEEP" and why == "protected name"):
            saved.discard(n)
        else:
            saved.add(n)
        print(f"{word:8} {n}  {why}".rstrip())
    if o.yes:
        save_branches(repo.path, saved)
    if not names:
        print("no branch to clean")
    return 1 if left else 0


def main():
    ap = argparse.ArgumentParser(prog="agent-clean", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s, b = sub.add_parser("sessions"), sub.add_parser("branches")
    s.add_argument("--project")
    s.add_argument("--orphans", action="store_true")
    s.add_argument("--days", type=int, default=14)
    s.add_argument("--open-saved", metavar="FILE")
    b.add_argument("--repo")
    b.add_argument("--drop", nargs="+", default=[], metavar="NAME")
    for p in (s, b):
        p.add_argument("names", nargs="*")
        p.add_argument("--yes", action="store_true")
    o = ap.parse_args()
    if o.cmd == "sessions" and o.days < 1:
        ap.error("--days must be 1 or more: younger sessions may still be in use")
    if o.cmd == "branches" and o.drop and o.names:
        ap.error("name the branches once: after --drop, or without --drop")
    return sessions(o) if o.cmd == "sessions" else branches(o)


if __name__ == "__main__":
    sys.exit(main())
