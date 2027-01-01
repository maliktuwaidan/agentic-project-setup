"""auto_ready: the conditions of a ship that agent-auto checks at the offer and again right before the land (decision 71): state,
switches, review, risk of the change, pull request, checks, security gate."""
import hashlib
import json
import re
import subprocess
import sys
import time

WINDOWS = {"normal": 0, "high": 900, "data": 1800}   # seconds of silence before a ship; the order is the rank
RANK = list(WINDOWS).index


def die(msg, code=1):
    print(f"agent-auto: {msg}", file=sys.stderr)
    sys.exit(code)


def git(*a, check=True):
    try:
        r = subprocess.run(["git", *a], capture_output=True, encoding="utf-8", errors="replace", timeout=300)
    except subprocess.TimeoutExpired:
        die(f"git {a[0]}: no answer in 300 s")
    if check and r.returncode:
        die(f"git {a[0]} failed: {r.stderr.strip()[:300]}")
    return r.stdout.strip() if not r.returncode else ""


def held(st):
    if st.get("hold"):
        return st["hold"]
    if st.get("until") and time.time() > st["until"]:
        return "the time budget is used up"
    return None


def builders(st):
    return {b for s in st["steps"].values() for b in s.get("built", [])}


# ---------- what the change does to stored data ----------
MIGRATION = re.compile(r"(?i)(^|/)(migrations?|migrate|alembic|versions|flyway|liquibase|changelogs?)/|\.sql$|(^|/)V\d[\w.]*__")
SCHEMA = re.compile(r"(?i)(^|/)(schema\.prisma|schema\.rb|structure\.sql)$")   # the whole shape in one file: a line that goes is a drop
# a column named deleted_at, a foreign key's on delete rule and the frame of an Ecto or Rails migration are no change of data by
# their name; "delete" and "change" alone stay risky
SAFE_WORDS = re.compile(r"(?i)\b(is_)?deleted(_(at|by|on))?\b|\bon_delete\b\s*(=>|:|=)\s*[\w.:]*|\bon delete (cascade|restrict|no action|set null|set default)\b"
                        r"|\bdef change\b|\balter table\b|\bexecute\W+create\b")
RISKY = re.compile(r"(?i)drop|truncat|delet|remov|renam|destroy|\bupdate(_all|_columns?)?\b|\bmodify\b|execut|run_?(sql|python)|\balter|\bchange|\bsave\b"
                   r"|\breplace\b|\bmerge\b|\bset\s+\w+\s*=|\bbackfill")
DIFF = ("-c", "core.quotePath=false", "diff", "--unified=0", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames", "--text",
        "--src-prefix=a/", "--dst-prefix=b/")


def stored(diff):
    """(files, lines): the migration and schema files a diff touches, and its lines there that can delete or rewrite stored data.
    shortcut: words, not a parser, so a harmless line can cost an hour; what no migration shows is the reviewer's to name."""
    files, lines, old, name, before = [], [], "", "", ""
    for line in diff.splitlines():
        head, before = before.startswith("--- ") and line.startswith("+++ "), line   # a file header is this pair, not a line that looks like one
        if line.startswith("diff --git "):   # no changed line starts so
            name = ""
        if line.startswith("--- "):
            old = line[6:].rstrip("\t")
        if head:
            name = old if line.startswith("+++ /dev/null") else line[6:].rstrip("\t")
            if MIGRATION.search(name) or SCHEMA.search(name):
                files.append(name)
        elif name in files[-1:] and line[:1] in "+-":
            text = line[1:].strip()
            gone = line[0] == "-" and SCHEMA.search(name) and text and "version:" not in text
            if gone or line[0] == "+" and not SCHEMA.search(name) and RISKY.search(SAFE_WORDS.sub("", text)):
                lines.append(f"{name}: {text[:100]}")
    return files, lines


# ---------- ready ----------
def part(cfg, key):
    v = cfg.get(key) if isinstance(cfg, dict) else None
    if v is not None and not isinstance(v, dict):
        die(f".agent-stack.json: .{key} is no object")
    return v or {}


def remote():
    """The git remote this repo was set up with (agent-repo-access setup): not every repo calls it origin."""
    r = subprocess.run(["agent-forge", "remote"], capture_output=True, text=True)
    name = r.stdout.strip()
    if r.returncode or not re.fullmatch(r"[\w][\w./-]*", name):
        die(f"agent-forge does not name this repo's remote: {(r.stderr or r.stdout).strip()[:300]}")
    return name


def facts(st, branch):
    """Every condition of a ship that the repo itself can answer, checked now. Dies at the first one that is not met."""
    if why := held(st):
        die(f"held: {why}", 4)
    if open_ := [f"{k} ({s['status']})" for k, s in st["steps"].items() if s["status"] != "done"]:
        die("steps not done: " + ", ".join(open_))
    if len(st["sessions"]) < st["count"]:
        die(f"{len(st['sessions'])} of {st['count']} sessions joined: words typed in the others would not be read (agent-auto join)")
    src = remote()
    head = re.search(r"^ref: refs/heads/(\S+)\s+HEAD$", git("ls-remote", "--symref", src, "HEAD"), re.M)
    if not head:
        die(f"the remote '{src}' names no default branch")
    base = f"refs/remotes/{src}/{head[1]}"
    git("fetch", "-q", src, f"+refs/heads/{head[1]}:{base}", f"+refs/heads/{branch}:refs/remotes/{src}/{branch}")
    try:   # the default branch's copy: a pull request cannot turn its own ship on
        cfg = json.loads(git("show", f"{base}:.agent-stack.json", check=False) or "{}")
    except ValueError:
        die(f".agent-stack.json on {head[1]} is no valid JSON")
    auto = part(cfg, "auto")
    if auto.get("ship") is not True:
        die(f"auto ship is off here: the owner sets .auto.ship to true in .agent-stack.json on {head[1]}")
    if part(cfg, "merge").get("policy", "auto") != "auto":
        die("merge policy is not 'auto' (.agent-stack.json): the owner merges")
    windows = {**WINDOWS, **part(auto, "windows")}
    if set(windows) != set(WINDOWS) or any(type(v) is not int or v < (k != "normal") for k, v in windows.items()):
        die(".auto.windows: seconds for normal (0: no wait), high and data (1 or more)")
    sha, rv = git("rev-parse", f"refs/remotes/{src}/{branch}"), st.get("review") or {}
    if rv.get("sha") != sha or rv.get("verdict") != "pass" or rv.get("by") in builders(st):
        die(f"no passed review of {sha[:12]}, the head of {branch}, by a session that built nothing")
    diff = git(*DIFF, f"{base}...{sha}")
    files, lines = stored(diff)
    # one version = the same content, or the same change on another base: an empty commit or a rebase makes no new one
    change = "\n".join(x for x in diff.splitlines() if x[:1] in ("+", "-"))
    keys = [git("rev-parse", f"{sha}^{{tree}}"), *([hashlib.sha256(change.encode()).hexdigest()] if change else [])]
    risk = max(rv["risk"], "data" if lines else "high" if files else "normal", key=RANK)
    return {"sha": sha, "keys": keys, "base": head[1], "ref": base, "window": windows[risk], "risk": risk, "why": lines or files or ["the reviewer named it"]}


def pull(pr):
    r = subprocess.run(["agent-forge", "pr", "head", str(pr)], capture_output=True, text=True)
    try:
        return json.loads(r.stdout)
    except ValueError:
        die(f"the forge does not say what PR {pr} holds: {(r.stderr or r.stdout).strip()[:300]}")


def green(pr, branch, f):
    """The pull request is this commit on its way to the default branch, its checks are green, the security gate passes."""
    end, first = time.time() + 2700, time.time() + 120
    while True:
        r = subprocess.run(["agent-forge", "pr", "checks", str(pr)], capture_output=True, text=True)
        if r.returncode != 8 and not (r.returncode and "no checks reported" in r.stderr and time.time() < first) or time.time() > end:
            break
        time.sleep(10)
    if r.returncode:
        die(f"checks on PR {pr} are not green (agent-forge pr checks {pr})")
    if gate := git("show", f"{f['ref']}:scripts/security-gate.sh", check=False):   # the default branch's copy, not the change's own
        if subprocess.run(["sh", "-s", "--", f["base"]], input=gate + "\n", text=True).returncode:
            die("the security gate blocks the ship")
    want = {"branch": branch, "sha": f["sha"], "base": f["base"], "state": "open", "fork": False}
    got = pull(pr)
    if len(str(got.get("sha"))) >= 12 and f["sha"].startswith(got["sha"]):   # some forges answer with a short one
        got["sha"] = f["sha"]
    if wrong := [f"{k} {got.get(k)} (want {v})" for k, v in want.items() if got.get(k) != v]:
        die(f"PR {pr} is not the reviewed change: " + ", ".join(wrong))
