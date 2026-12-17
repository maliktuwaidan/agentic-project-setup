#!/usr/bin/env python3
"""agent-clean: after /retro, delete finished sessions and the branches they left behind (decision 46).

  agent-clean sessions [ID...] [--project PATH] [--yes]   plan, or with --yes delete, the named audited sessions
  agent-clean branches [NAME...] [--repo PATH] [--yes]    classify the branches those sessions used; --yes removes MERGED
  agent-clean branches --drop NAME... [--repo PATH] --yes remove an unmerged branch nobody needs (a backup ref is kept)

No --yes: nothing changes. A deleted transcript cannot be restored; its branch list is saved first, for `branches`.
No NAME: saved branches of deleted sessions, the current session's branches, and lessons/* in the kit clone.
Every removed branch is logged with its commit in ~/.local/state/agent-stack/clean/removed.log.
Procedure: ~/.claude/skills/lesson/cleanup.md (read by /retro).
"""
import argparse, datetime, glob, json, os, re, shutil, subprocess, sys, time

HOME = os.path.expanduser("~")
CLAUDE = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(HOME, ".claude")
ROOT = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "agent-stack")
STATE, SAVED = os.path.join(ROOT, "clean"), os.path.join(ROOT, "clean", "branches.json")
CURRENT, OPEN_S = os.environ.get("CLAUDE_CODE_SESSION_ID", ""), 600
PER_SESSION = ("file-history", "tasks", "debug", "session-env", "image-cache", "uploads", "dev-mods")
PROTECTED = re.compile(r"^(main|master|develop|dev|staging|production|prod|gh-pages|HEAD)$|^(release|hotfix|renovate|release-please)[-/]")
USES = re.compile(r"\bgit\b[^\n;&|]*?\b(?:switch\s+(?:-c|-C|--create)|checkout\s+-[bB]|worktree\s+add|push)\b([^\n;&|]*)")
ENV = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_AUTHOR_NAME="agent-clean", GIT_AUTHOR_EMAIL="agent-clean@localhost",
           GIT_COMMITTER_NAME="agent-clean", GIT_COMMITTER_EMAIL="agent-clean@localhost")


def run(*a, cwd=None):
    try:
        r = subprocess.run(a, cwd=cwd, env=ENV, capture_output=True, text=True, errors="replace", timeout=180)
        return r.returncode, r.stdout.strip(), r.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, "", str(e)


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


def inside(path, root):
    path, root = os.path.realpath(path), os.path.realpath(root)
    return path == root or path.startswith(root.rstrip("/") + "/")


def main_checkout(path):
    """Main checkout of the repo that holds path (also from a linked worktree), or ''."""
    rc, out, _ = run("git", "-C", path, "worktree", "list", "--porcelain")
    return os.path.realpath(out.splitlines()[0][9:]) if rc == 0 and out else ""


def belongs(path, repo):
    """Is path (maybe a removed folder) in this repo, linked worktrees included?"""
    return bool(path) and (main_checkout(path) == repo.path if os.path.isdir(path) else inside(path, repo.path))


class Repo:
    def __init__(s, path):
        s.path = main_checkout(path) or sys.exit(f"agent-clean: not a git repo: {path}")
        remotes = s.git("remote")[1].split()
        s.remote = "origin" if "origin" in remotes else remotes[0] if remotes else ""
        if s.remote and s.git("fetch", "-q", "--prune", s.remote)[0]:
            sys.exit(f"agent-clean: cannot fetch {s.remote} in {s.path}: nothing changed")
        head = s.git("symbolic-ref", "-q", "--short", f"refs/remotes/{s.remote}/HEAD")[1] if s.remote else ""
        names = [head.split("/", 1)[1]] if "/" in head else ["main", "master"]
        pre = f"refs/remotes/{s.remote}/" if s.remote else "refs/heads/"
        s.default = next((n for n in names if s.sha(pre + n)), "") or sys.exit(f"agent-clean: no default branch found in {s.path}")
        s.base = pre + s.default
        s.git("worktree", "prune")

    def git(s, *a):
        return run("git", "-C", s.path, *a)

    def sha(s, ref):
        return s.git("rev-parse", "-q", "--verify", ref + "^{commit}")[1]

    def tips(s, name):
        t = {"local": s.sha("refs/heads/" + name), "remote": s.sha(f"refs/remotes/{s.remote}/{name}") if s.remote else ""}
        return {k: v for k, v in t.items() if v}

    def names(s):
        out = set(s.git("for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads")[1].split())
        if s.remote:
            out |= set(s.git("for-each-ref", "--format=%(refname:lstrip=3)", f"refs/remotes/{s.remote}")[1].split())
        return {n for n in out if n != s.default and not PROTECTED.match(n)}

    def landed(s, name, sha):
        """Is everything on this tip already in the default branch? Merge, squash merge or rebase merge."""
        if s.git("merge-base", "--is-ancestor", sha, s.base)[0] == 0:
            return True
        rc, out, _ = s.git("merge-tree", "--write-tree", s.base, sha)          # merging it would change nothing
        if rc == 0 and out.splitlines()[0] == s.git("rev-parse", s.base + "^{tree}")[1]:
            return True
        mb = s.git("merge-base", s.base, sha)[1]
        one = mb and s.git("commit-tree", sha + "^{tree}", "-p", mb, "-m", "x")[1]   # the branch as one commit
        if one and s.git("cherry", s.base, one)[1].startswith("-"):
            return True
        if mb and name.startswith("lessons/"):                                  # inbox entries landed by a triage PR
            files = s.git("diff", "--name-only", mb, sha)[1].splitlines()
            if files == ["LESSONS-INBOX.md"]:
                have = set(s.git("show", s.base + ":LESSONS-INBOX.md")[1].splitlines())
                new = [x[1:] for x in s.git("diff", "-U0", mb, sha)[1].splitlines() if x[:1] == "+" and x[:3] != "+++"]
                return all(not x.strip() or x in have for x in new)
        return False

    def worktree(s, name):
        for i, block in enumerate(s.git("worktree", "list", "--porcelain")[1].split("\n\n")):
            rows = block.splitlines()
            if f"branch refs/heads/{name}" in rows:
                return rows[0][9:], i == 0
        return "", False


def agents():
    """Sessions Claude Code knows of (running, and finished background ones), or None when it cannot say."""
    rc, out, _ = run("claude", "agents", "--json", "--all", cwd=HOME)
    try:
        d = json.loads(out) if rc == 0 else None
        return d if isinstance(d, list) else None
    except ValueError:
        return None


def alive(a):
    return bool(a.get("pid") or a.get("status")) or a.get("state") in ("working", "blocked")


def processes():
    for p in glob.glob("/proc/[0-9]*"):
        try:
            with open(p + "/cmdline", "rb") as fh:
                yield os.path.realpath(os.readlink(p + "/cwd")), fh.read().decode("utf-8", "replace").split("\0")
        except OSError:
            continue


def resumes(argv, sid):   # a command that only names the id (this one, its shell) does not count
    return any(b == sid and a in ("-r", "--resume", "--session-id") or b in ("--resume=" + sid, "--session-id=" + sid)
               for a, b in zip(argv, argv[1:]))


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


def why_keep(sid, row, known, procs):
    files = transcripts(sid)
    if not files:
        return "no transcript (already deleted)"
    mt = max(os.path.getmtime(f) for f in files)
    if sid == CURRENT:
        return "this session: the next /retro deletes it"
    if not row or not row.get("audited"):
        return "not audited by /retro"
    if mt > row.get("mtime", 0) + 1 or str(datetime.date.fromtimestamp(mt)) > row.get("audited_on", ""):
        return "changed after its audit"
    if time.time() - mt < OPEN_S:
        return "changed in the last 10 minutes"
    if any(a.get("sessionId") == sid and alive(a) for a in known) or any(resumes(argv, sid) for _, argv in procs):
        return "still open"
    return ""


def delete_session(sid, known):
    for a in known:   # finished background session: Claude Code drops its row and its clean worktree
        if a.get("sessionId") == sid and a.get("id"):
            rc, out, err = run("claude", "rm", str(a["id"]), cwd=HOME)
            if rc:
                return "claude rm refused: " + ((err or out).splitlines() or ["no reason given"])[0]
    gone = [p for pat in (sid, sid + ".jsonl", sid + ".jsonl.superseded-*", sid + ".orphaned-*.jsonl")
            for p in glob.glob(os.path.join(CLAUDE, "projects", "*", pat))]
    gone += [os.path.join(CLAUDE, d, sid + x) for d in PER_SESSION for x in ("", ".txt", ".json")]
    gone.append(os.path.join(ROOT, "hiccups", "live", sid + ".jsonl"))
    for p in gone:
        try:
            shutil.rmtree(p) if os.path.isdir(p) and not os.path.islink(p) else os.remove(p)
        except FileNotFoundError:
            pass
        except OSError as e:
            return f"could not delete {p}: {e.strerror}"
    return ""


def sessions(o):
    if bad := [i for i in o.names if not re.fullmatch(r"[0-9A-Za-z_-]{2,64}", i)]:
        sys.exit(f"agent-clean: not a session id: {bad[0]}")
    if o.yes and not o.names:
        sys.exit("agent-clean: --yes needs the ids of the finished sessions (run it without --yes to list them)")
    rows, known, procs = audited(), agents(), list(processes())
    if known is None:
        sys.exit("agent-clean: 'claude agents --json --all' failed, so open sessions are unknown: nothing deleted")
    repo, rc = Repo(o.project), 0
    ids = o.names or sorted(k for k, r in rows.items() if r.get("audited") and transcripts(k) and belongs(r.get("repo"), repo))
    for sid in ids:
        row = rows.get(sid, {})
        keep = why_keep(sid, row, known, procs)
        if not keep and not belongs(row.get("repo"), repo):
            keep = "belongs to another repo: run it there"
        used = [] if keep else sorted(used_branches(sid, repo))
        if not keep and o.yes:
            save_branches(repo.path, set(jload(SAVED, {}).get(repo.path, [])) | set(used))   # first: the transcript is the only source
            keep = delete_session(sid, known)
            if not keep:
                log("session", repo.path, sid, ",".join(used) or "-")
        rc |= bool(keep and o.names)
        word = "KEEP" if keep else "DELETED" if o.yes else "DELETE"
        print(f"{word:8} {sid}  {keep or 'branches: ' + (', '.join(used) or 'none')}")
    if not ids:
        print("no audited session to delete")
    return rc


def remove(repo, name, tips, drop, known, procs):
    """Remove worktree, local and remote branch. Returns the reason it was kept, or ''."""
    wt, is_main = repo.worktree(name)
    if wt and os.path.isdir(wt):
        if run("git", "-C", wt, "status", "--porcelain")[1]:
            return f"uncommitted files in {wt}"
        if is_main:
            if any(alive(a) and a.get("sessionId") != CURRENT and os.path.realpath(a.get("cwd") or "/") == repo.path for a in known):
                return "another open session uses the main checkout"
            if repo.git("switch", "-q", repo.default)[0]:
                return f"could not switch the main checkout to {repo.default}"
            repo.git("merge", "-q", "--ff-only", repo.base)
        else:
            if any(inside(cwd, wt) for cwd, _ in procs):
                return f"a process runs in {wt}"
            rc, _, err = repo.git("worktree", "remove", wt)
            if rc:
                return (err.splitlines() or ["worktree remove failed"])[0]
    if drop:
        for side, sha in tips.items():
            if repo.git("update-ref", f"refs/agent-stack/dropped/{name}/{side}-{sha[:12]}", sha)[0]:
                return "could not write the backup ref"
    if "remote" in tips:   # only when the remote branch is still the commit that was checked
        ref = "refs/heads/" + name
        rc, _, err = repo.git("push", "-q", "--no-verify", f"--force-with-lease={ref}:{tips['remote']}", repo.remote, ":" + ref)
        if rc:
            return "remote delete refused: " + (err.splitlines() or ["no reason given"])[-1]
    if "local" in tips and repo.git("update-ref", "-d", "refs/heads/" + name, tips["local"])[0]:
        return "local branch moved or is locked"
    repo.git("config", "--remove-section", "branch." + name)
    for side, sha in tips.items():
        log("dropped" if drop else "merged", repo.path, f"{side}:{name}", sha)
    return ""


def branches(o):
    repo = Repo(o.repo)
    saved = set(jload(SAVED, {}).get(repo.path, []))
    names = set(o.names or o.drop or saved)
    if not o.names and not o.drop:
        if CURRENT:
            names |= used_branches(CURRENT, repo)
        kit = jload_text(os.path.join(CLAUDE, "agent-stack", "kit-path"))
        if kit and os.path.realpath(kit) == repo.path:
            names |= set(repo.git("for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads/lessons")[1].split())
    known, procs, left = agents() or [], list(processes()), 0
    for n in sorted(names):
        tips = repo.tips(n)
        if not tips:
            word, why = "GONE", ""
        elif n == repo.default or PROTECTED.match(n):
            word, why = "KEEP", "protected name"
        elif o.drop or all(repo.landed(n, t) for t in tips.values()):
            why = remove(repo, n, tips, bool(o.drop), known, procs) if o.yes else ""
            word = "KEEP" if why else ("DROP" if o.drop else "MERGED") if not o.yes else "REMOVED"
            why = why or "+".join(tips) + " " + " ".join(sorted({t[:12] for t in tips.values()}))
        else:
            ahead = max(int(repo.git("rev-list", "--count", f"{repo.base}..{t}")[1] or 0) for t in tips.values())
            word, why = "LEFTOVER", f"{ahead} commit(s) not in {repo.default} ({'+'.join(tips)}): land it, or --drop it"
        left += word in ("LEFTOVER", "KEEP")
        if word in ("GONE", "REMOVED") or (word == "KEEP" and why == "protected name"):
            saved.discard(n)
        elif o.yes or n in saved:
            saved.add(n)
        print(f"{word:8} {n}  {why}".rstrip())
    save_branches(repo.path, saved)
    if not names:
        print("no branch to clean")
    return 1 if left else 0


def jload_text(p):
    try:
        with open(p, encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return ""


def main():
    ap = argparse.ArgumentParser(prog="agent-clean", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s, b = sub.add_parser("sessions"), sub.add_parser("branches")
    s.add_argument("--project", default=".")
    b.add_argument("--repo", default=".")
    b.add_argument("--drop", nargs="+", default=[], metavar="NAME")
    for p in (s, b):
        p.add_argument("names", nargs="*")
        p.add_argument("--yes", action="store_true")
    o = ap.parse_args()
    if o.cmd == "branches" and o.drop and o.names:
        ap.error("name the branches once: after --drop, or without --drop")
    return sessions(o) if o.cmd == "sessions" else branches(o)


if __name__ == "__main__":
    sys.exit(main())
