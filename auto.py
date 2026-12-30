#!/usr/bin/env python3
"""agent-auto: state and ship window of an auto build (decision 71). Rules: 03e-AUTO.md (AUTO.md in the kit folder).
  agent-auto init FEATURE --plan PATH [--hours N] STEP[:AFTER,AFTER]...   one state file per feature, shared by all worktrees
  agent-auto status [FEATURE]                   steps, who has them, what can start, why it is held
  agent-auto claim FEATURE STEP [--take]        this session starts a step (--take: over from a session that ended)
  agent-auto done|fail|park FEATURE STEP TEXT   result, reason or open question; the 3rd fail of a step holds the build
  agent-auto review FEATURE SHA pass|fail --risk normal|high|data   by a session that built no step
  agent-auto hold FEATURE TEXT | resume FEATURE
  agent-auto offer FEATURE PR --branch B [--backup TEXT]   checks all, prints the notice to show the owner
  agent-auto ship FEATURE PR                    in the background: waits until the notice was shown, then the window, then lands
Switches, read from the default branch only: .agent-stack.json .auto.ship (true) and .auto.windows (seconds per risk).
Risk: normal 300 s; high (stored data's shape, login, payments, secrets) 900 s; data (deletes or rewrites stored data) 3600 s and
only with a tested backup. The reviewer names it; a migration in the change makes it at least high, a risky line in one data.
The owner's words are read from the session transcripts: any message after the notice, in any session of the build, holds the ship; `ship N` lands it.
What cannot be read never ships. Exit: 0 done, 1 refused, 4 held."""
import argparse
import fcntl
import glob
import hashlib
import json
import os
import re
import subprocess
import sys
import time

from auto_proof import migrations, risky, shown, typed   # installed beside this command

TRIES = 3
WINDOWS = {"normal": 300, "high": 900, "data": 3600}   # seconds of silence before a ship; the order is the rank


def die(msg, code=1):
    print(f"agent-auto: {msg}", file=sys.stderr)
    sys.exit(code)


def git(*a, check=True):
    r = subprocess.run(["git", *a], capture_output=True, text=True)
    if check and r.returncode:
        die(f"git {a[0]} failed: {r.stderr.strip()[:300]}")
    return r.stdout.strip() if not r.returncode else ""


def me():
    sid = os.environ.get("AGENT_SESSION_ID") or os.environ.get("CLAUDE_CODE_SESSION_ID") or ""
    if not re.fullmatch(r"[\w-]{2,64}", sid):
        die("no session id in the environment: run it from an agent session")
    return sid


def folder():
    common = git("rev-parse", "--path-format=absolute", "--git-common-dir")
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    name = os.path.basename(os.path.dirname(common)) + "-" + hashlib.sha256(common.encode()).hexdigest()[:8]
    return os.path.join(base, "agent-stack", "auto", name)


def path_of(feature):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,60}", feature):
        die("feature: lower case letters, digits and '-'")
    return os.path.join(folder(), feature + ".json")


def load(feature):
    try:
        with open(path_of(feature)) as f:
            return json.load(f)
    except FileNotFoundError:
        die(f"no auto build '{feature}' in this repo (agent-auto status)")
    except ValueError:
        die(f"state file of '{feature}' is broken: {path_of(feature)}")


class Change:
    """with Change(feature) as st: the state under a lock, written back whole when the block ends without an error."""

    def __init__(self, feature):
        self.feature, self.path = feature, path_of(feature)

    def __enter__(self):
        if not os.path.exists(self.path):
            load(self.feature)
        self.lock = open(self.path + ".lock", "w")
        fcntl.flock(self.lock, fcntl.LOCK_EX)
        self.st = load(self.feature)
        return self.st

    def __exit__(self, kind, *_):
        if kind is None:
            save(self.path, self.st)
        self.lock.close()


def save(path, st):
    with open(path + ".tmp", "w") as f:
        json.dump(st, f, indent=1)
    os.replace(path + ".tmp", path)


def step_of(st, name):
    return st["steps"].get(name) or die(f"no step '{name}': {', '.join(st['steps'])}")


def ready(st):
    done = {k for k, s in st["steps"].items() if s["status"] == "done"}
    return [k for k, s in st["steps"].items() if s["status"] in ("waiting", "failed") and set(s["after"]) <= done]


def held(st):
    if st.get("hold"):
        return st["hold"]
    if st.get("until") and time.time() > st["until"]:
        return "the time budget is used up"
    return None


def show(st):
    print(f"{st['feature']}: plan {st['plan']}" + (f", HELD: {held(st)}" if held(st) else ""))
    for k, s in st["steps"].items():
        print(f"  {k}: {s['status']}" + (f", session {s['by']}" if s.get("by") else "")
              + (f", failed {s['fails']} of {TRIES}" if s["fails"] else "") + (f": {s['text']}" if s.get("text") else ""))
    if not held(st):
        print("can start: " + (", ".join(ready(st)) or "none"))


def init(a):
    st = {"feature": a.feature, "plan": a.plan, "source": me(), "steps": {}, "hold": None,
          "until": time.time() + a.hours * 3600 if a.hours else None}
    for x in a.steps:
        name, _, after = x.partition(":")
        if not re.fullmatch(r"[\w.-]+", name) or name in st["steps"]:
            die(f"bad or repeated step: {x}")
        after = [y for y in after.split(",") if y]
        if missing := [y for y in after if y not in st["steps"]]:   # only steps named before it: no loop is possible
            die(f"{name} waits for {missing[0]}, which is not named before it")
        st["steps"][name] = {"status": "waiting", "after": after, "fails": 0}
    p = path_of(a.feature)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    if os.path.exists(p):
        die(f"'{a.feature}' exists: agent-auto status {a.feature}")
    save(p, st)
    show(st)


def claim(a):
    with Change(a.feature) as st:
        if why := held(st):
            die(f"held: {why}", 4)
        s, sid = step_of(st, a.step), me()
        if s["status"] == "running" and s["by"] != sid and not a.take:
            die(f"{a.step} runs in session {s['by']}: it ended? claim it with --take")
        if s["status"] != "running" and a.step not in ready(st):
            die(f"{a.step} is {s['status']}, waits for: {', '.join(s['after']) or 'nothing'}")
        s["built"] = sorted({*s.get("built", []), sid})
        s.update(status="running", by=sid)
    print(f"{a.step}: yours. Plan: {st['plan']}")


def close(a):
    with Change(a.feature) as st:
        s = step_of(st, a.step)
        if s["status"] != "running" or s["by"] != me():
            die(f"{a.step} is not running in this session (claim it first)")
        s.update(status={"done": "done", "fail": "failed", "park": "parked"}[a.cmd], text=a.text)
        if a.cmd == "fail":
            s["fails"] += 1
            if s["fails"] >= TRIES:
                st["hold"] = f"{a.step} failed {TRIES} times: {a.text}"
    show(st)


def review(a):
    with Change(a.feature) as st:
        sid = me()
        if any(sid in s.get("built", []) for s in st["steps"].values()):
            die("this session built a step: another session reviews")
        if not re.fullmatch(r"[0-9a-f]{40}", a.sha):
            die("SHA: the full 40 characters of the reviewed commit")
        st["review"] = {"sha": a.sha, "verdict": a.verdict, "risk": a.risk, "by": sid}
    print(f"review of {a.sha[:12]}: {a.verdict}, risk {a.risk}")


def hold(a):
    with Change(a.feature) as st:
        st["hold"] = a.text if a.cmd == "hold" else None
        if a.cmd == "resume":   # a parked step can start again, a step that failed out gets new tries
            for s in st["steps"].values():
                s.update(status="waiting" if s["status"] == "parked" else s["status"], fails=0)
            if st.get("until") and time.time() > st["until"]:
                st["until"] = None
    show(st)


# ---------- ship ----------
def answer(st):
    """'ship', 'hold: <words>' or None: the owner's last words since the offer, in any session of this build."""
    o, said = st["offer"], []
    for sid in dict.fromkeys([o["by"], st["source"], st["review"]["by"], *(b for s in st["steps"].values() for b in s.get("built", []))]):
        t = typed(sid, o["at"])
        if t is None and sid == o["by"]:
            return "hold: this session's transcript cannot be read"
        said += t or []   # another session may be gone; its words then hold nothing
    if not said:
        return None
    _, text, sure = max(said)
    return "ship" if sure and re.fullmatch(rf"(?i)ship\s+#?{o['pr']}[.!]?", text) else f"hold: the owner wrote: {text[:200]}"


def facts(st, branch):
    """Every condition of a ship, checked now. Dies at the first one that is not met."""
    if why := held(st):
        die(f"held: {why}", 4)
    if open_ := [f"{k} ({s['status']})" for k, s in st["steps"].items() if s["status"] != "done"]:
        die("steps not done: " + ", ".join(open_))
    remote = "origin"
    head = re.search(r"^ref: refs/heads/(\S+)\s+HEAD$", git("ls-remote", "--symref", remote, "HEAD"), re.M)
    if not head:
        die("the remote names no default branch")
    base = f"refs/remotes/{remote}/{head[1]}"
    git("fetch", "-q", remote, f"+refs/heads/{head[1]}:{base}", f"+refs/heads/{branch}:refs/remotes/{remote}/{branch}")
    try:   # the default branch's copy: a pull request cannot turn its own ship on
        cfg = json.loads(git("show", f"{base}:.agent-stack.json", check=False) or "{}")
    except ValueError:
        die(f".agent-stack.json on {head[1]} is no valid JSON")
    auto = cfg.get("auto") or {}
    if auto.get("ship") is not True:
        die(f"auto ship is off here: the owner sets .auto.ship to true in .agent-stack.json on {head[1]}")
    if (cfg.get("merge") or {}).get("policy", "auto") != "auto":
        die("merge policy is not 'auto' (.agent-stack.json): the owner merges")
    sha, rv = git("rev-parse", f"refs/remotes/{remote}/{branch}"), st.get("review") or {}
    if rv.get("sha") != sha or rv.get("verdict") != "pass":
        die(f"no passed review of {sha[:12]}, the head of {branch}")
    windows = {**WINDOWS, **(auto.get("windows") or {})}
    if set(windows) != set(WINDOWS) or any(type(v) is not int or v < 1 for v in windows.values()):
        die(".auto.windows: seconds for normal, high and data")
    diff = git("diff", "--unified=0", "--no-color", "--no-ext-diff", f"{base}...{sha}")
    lines, files = risky(diff), migrations(diff)
    risk = max(rv.get("risk", "data"), "data" if lines else "high" if files else "normal", key=list(WINDOWS).index)
    return {"sha": sha, "base": head[1], "window": windows[risk], "risk": risk, "why": lines or files or ["the reviewer named it"]}


def green(pr):
    end = time.time() + 2700
    while (rc := subprocess.run(["agent-forge", "pr", "checks", str(pr)], capture_output=True).returncode) == 8 and time.time() < end:
        time.sleep(20)
    if rc:
        die(f"checks on PR {pr} are not green (agent-forge pr checks {pr})")
    gate = os.path.join(git("rev-parse", "--show-toplevel"), "scripts", "security-gate.sh")
    if os.path.exists(gate) and subprocess.run(["sh", gate]).returncode:
        die("the security gate blocks the ship")


def offer(a):
    st = load(a.feature)
    f = facts(st, a.branch)
    if f["risk"] == "data" and not a.backup:
        die("it deletes or rewrites stored data (" + "; ".join(f["why"][:5]) + "): make a backup, restore it once as a test, then --backup '<where, when, restore result>'")
    green(a.pr)
    mark = f"SHIP PR {a.pr} {f['sha'][:12]}"
    with Change(a.feature) as st:
        st["offer"] = {"pr": a.pr, "branch": a.branch, "sha": f["sha"], "mark": mark, "at": time.time(), "by": me(), "risk": f["risk"]}
    print(f"Show the owner this text, word for word:\n\n{mark}: {a.feature} goes to {f['base']} and to production.")
    if f["risk"] != "normal":
        print(f"Risk {f['risk']}: " + "; ".join(f["why"][:5]) + (f"\nBackup: {a.backup}" if a.backup else ""))
    mins, secs = divmod(f["window"], 60)
    print(f"It ships {mins} min" + (f" {secs} s" if secs else "") + " after this message, unless you write anything here or in another session "
          f"of this build. `ship {a.pr}` ships it now.")
    print(f"\nThen start in the background: agent-auto ship {a.feature} {a.pr}")


def ship(a):
    st = load(a.feature)
    o = st.get("offer") or {}
    if o.get("pr") != a.pr or o.get("landed"):
        die(f"no open offer for PR {a.pr}: agent-auto offer first")
    if o["by"] != me():
        die("the session that made the offer ships it")
    end = time.time() + 600
    while not (seen := shown(o["by"], o["mark"], o["at"])):
        if time.time() > end:
            die("the notice was not shown in this session within 10 minutes: nothing shipped")
        time.sleep(1)
    end = seen + facts(load(a.feature), o["branch"])["window"]
    while not (said := answer(st)) and (left := end - time.time()) > 0:
        if why := held(load(a.feature)):
            die(f"held: {why}", 4)
        time.sleep(min(5, left))
    if said and said != "ship":
        die(f"{said}. Not shipped. The owner ships it with `ship {a.pr}`", 4)
    green(a.pr)
    f = facts(load(a.feature), o["branch"])   # again, last: a new commit, a hold, a switch turned off
    if f["sha"] != o["sha"]:
        die("the branch has a new commit: offer again")
    said = answer(st)   # again: words typed while the checks ran
    if said and said != "ship":
        die(f"{said}. Not shipped. The owner ships it with `ship {a.pr}`", 4)
    if not said and list(WINDOWS).index(f["risk"]) > list(WINDOWS).index(o["risk"]):
        die("the risk is higher than in the notice: offer again")
    if rc := subprocess.run(["agent-forge", "pr", "land", str(a.pr)], env={**os.environ, "AGENT_FORGE_HEAD": o["sha"]}).returncode:
        die(f"land failed ({rc}): nothing is assumed, read the text above")
    with Change(a.feature) as st:
        st["offer"]["landed"] = time.time()
    print(f"PR {a.pr} landed ({'the owner typed ship' if said else 'no objection'}). Now the deploy steps of docs/DEPLOY.md, live checks and rollback included.")


def main():
    p = argparse.ArgumentParser(prog="agent-auto", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    def add(name, run, *args):
        s = sub.add_parser(name)
        for x in args:
            s.add_argument(x)
        s.set_defaults(run=run)
        return s
    s = add("init", init, "feature")
    s.add_argument("--plan", required=True)
    s.add_argument("--hours", type=float)
    s.add_argument("steps", nargs="+")
    s = sub.add_parser("status")
    s.add_argument("feature", nargs="?")
    s.set_defaults(run=lambda a: [show(load(x)) for x in ([a.feature] if a.feature else
                   sorted(os.path.basename(f)[:-5] for f in glob.glob(os.path.join(folder(), "*.json"))))] or print("no auto build in this repo"))
    add("claim", claim, "feature", "step").add_argument("--take", action="store_true")
    for name in ("done", "fail", "park"):
        add(name, close, "feature", "step", "text")
    s = add("review", review, "feature", "sha")
    s.add_argument("verdict", choices=["pass", "fail"])
    s.add_argument("--risk", choices=list(WINDOWS), required=True)
    add("hold", hold, "feature", "text")
    add("resume", hold, "feature")
    for name, run in (("offer", offer), ("ship", ship)):
        add(name, run, "feature").add_argument("pr", type=int)
    sub.choices["offer"].add_argument("--branch", required=True)
    sub.choices["offer"].add_argument("--backup")
    a = p.parse_args()
    a.run(a)


if __name__ == "__main__":
    main()
