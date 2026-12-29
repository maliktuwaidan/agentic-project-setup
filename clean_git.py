"""git and process checks for agent-clean: what is merged, what is in use, how a branch is removed."""
import glob, json, os, re, subprocess

from hiccup_list import LIST, SESSION_ID

HOME, CURRENT = os.path.expanduser("~"), os.environ.get("CLAUDE_CODE_SESSION_ID", "")
PROTECTED = re.compile(r"^(main|master|develop|dev|staging|production|prod|gh-pages|HEAD)$|^(release|hotfix|renovate|release-please)[-/]")
ENV = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_AUTHOR_NAME="agent-clean", GIT_AUTHOR_EMAIL="agent-clean@localhost",
           GIT_COMMITTER_NAME="agent-clean", GIT_COMMITTER_EMAIL="agent-clean@localhost")


def run(*a, cwd=None):
    try:
        r = subprocess.run(a, cwd=cwd, env=ENV, capture_output=True, text=True, errors="replace", timeout=180)
        return r.returncode, r.stdout.strip(), r.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, "", str(e)


def die(msg):
    raise SystemExit("agent-clean: " + msg)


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
        s.path = main_checkout(path) or die(f"not a git repo: {path}")
        remotes = s.git("remote")[1].split()
        s.remote = "origin" if "origin" in remotes else remotes[0] if remotes else ""
        if s.remote and s.git("fetch", "-q", "--prune", s.remote)[0]:
            die(f"cannot fetch {s.remote} in {s.path}: nothing changed")
        head = s.git("symbolic-ref", "-q", "--short", f"refs/remotes/{s.remote}/HEAD")[1] if s.remote else ""
        names = [head.split("/", 1)[1]] if "/" in head else ["main", "master"]
        pre = f"refs/remotes/{s.remote}/" if s.remote else "refs/heads/"
        s.default = next((n for n in names if s.sha(pre + n)), "") or die(f"no default branch found in {s.path}")
        s.base = pre + s.default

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


def full_ids(names, live, projects):
    """(full ids of the named sessions, each once; 1 when a name was refused, its KEEP line is printed). live: open sessions.
    An exact id wins, else a start of 4 characters or more that one session has, if every source of ids was read."""
    shut, ids, bad = [], {}, 0

    def read(*p):
        p = os.path.join(*p)
        try:
            if not p.endswith(".json"):
                return os.listdir(p)
            with open(p, encoding="utf-8") as fh:
                return list(json.load(fh))
        except (OSError, ValueError) as e:
            if os.path.islink(p) or not isinstance(e, (FileNotFoundError, NotADirectoryError)):
                shut.append(p)
            return []
    index = os.path.join(os.path.dirname(LIST), "hiccups")
    found = [f for d in read(projects) for f in read(projects, d) if ".jsonl" in f] + [k for d in read(index) for k in read(index, d, "index.json")]
    # up to the first dot: X.orphaned-1.jsonl and X.jsonl.superseded-1 belong to session X
    known = {k.split(".")[0] for k in [*live, *found] if k}
    for n in names:
        hits = [n] if n in known else sorted(k for k in known if k.startswith(n))
        why = ("too short: give at least 4 characters of the id" if len(n) < 4 and n not in known else
               f"ambiguous, {len(hits)} sessions match: {', '.join(hits)}" if len(hits) > 1 else
               f"cannot read {shut[0]}, so only a full id counts" if shut and n not in known else
               "unknown id" if not hits else
               "" if re.fullmatch(SESSION_ID, hits[0]) else f"only {hits[0]!r} matches, not a session id")
        if why:
            bad = 1
            print(f"KEEP     {n}  {why}")
        else:
            ids[hits[0]] = True
    return list(ids), bad


def alive(a):
    return bool(a.get("pid") or a.get("status")) or a.get("state") in ("working", "blocked")


def processes():
    """(pid, cwd, argv, session id in its environment) of every process we may read."""
    out = []
    for p in glob.glob("/proc/[0-9]*"):
        try:
            with open(p + "/cmdline", "rb") as fh:
                argv = fh.read().decode("utf-8", "replace").split("\0")
            with open(p + "/environ", "rb") as fh:
                m = re.search(rb"(?:^|\0)CLAUDE_CODE_SESSION_ID=([^\0]*)", fh.read())
            out.append((int(p[6:]), os.path.realpath(os.readlink(p + "/cwd")), argv, m.group(1).decode() if m else ""))
        except OSError:
            continue
    return out


def ancestors():
    """This process and its parents: the session that runs the clean up."""
    pid, out = os.getpid(), set()
    while pid > 1 and pid not in out:
        out.add(pid)
        try:
            with open(f"/proc/{pid}/stat") as fh:
                pid = int(fh.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return out


def resumes(argv, sid):   # a command that only names the id (this one, its shell) does not count
    return any(b == sid and a in ("-r", "--resume", "--session-id") or b in ("--resume=" + sid, "--session-id=" + sid)
               for a, b in zip(argv, argv[1:]))


def in_use(repo, wt, is_main, known, procs, mine=()):
    """Who else works in this worktree, or ''. Pids in mine do not count."""
    if is_main:
        if known is None:
            return "open sessions are unknown ('claude agents' failed)"
        for a in known:
            if alive(a) and a.get("sessionId") != CURRENT and inside(a.get("cwd") or "/", wt) \
                    and run("git", "-C", a["cwd"], "rev-parse", "--show-toplevel")[1] == wt:
                return "another open session uses the main checkout"
    elif any(inside(cwd, wt) and pid not in mine for pid, cwd, _, _ in procs):
        return f"a process runs in {wt}"
    return ""


def based_on(repo, name):
    """Open GitHub PRs with this branch as their base: deleting it would close them."""
    if not repo.remote or "github.com" not in repo.git("remote", "get-url", repo.remote)[1]:
        return ""
    rc, out, _ = run("gh", "pr", "list", "--base", name, "--state", "open", "--json", "number", "--jq", ".[].number", cwd=repo.path)
    return ", ".join("#" + n for n in out.split()) if rc == 0 else ""


def blocked(repo, name, tips, known, procs):
    """Why this branch must stay for now, or ''."""
    wt, is_main = repo.worktree(name)
    if wt and os.path.isdir(wt):
        rc, out, _ = run("git", "-C", wt, "status", "--porcelain")
        if rc or out:
            return f"uncommitted files in {wt}"
        if why := in_use(repo, wt, is_main, known, procs):
            return why
    prs = based_on(repo, name) if "remote" in tips else ""
    return f"open PR {prs} is based on it: retarget it first" if prs else ""


def remove(repo, name, tips, drop, log):
    """Remove worktree, local and remote branch; call blocked() first. Returns the reason it was kept, or ''."""
    wt, is_main = repo.worktree(name)
    if wt and os.path.isdir(wt):
        if is_main:
            if repo.git("switch", "-q", repo.default)[0]:
                return f"could not switch the main checkout to {repo.default}"
            repo.git("merge", "-q", "--ff-only", repo.base)
        else:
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
