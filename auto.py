#!/usr/bin/env python3
"""agent-auto: state and ship window of an auto build (decision 71). Rules: 03e-AUTO.md (AUTO.md in the kit folder).
  agent-auto init FEATURE --plan PATH --sessions N [--hours N] STEP[:AFTER,AFTER]...   N: sessions of this build, this one included
  agent-auto join FEATURE                       each other session, first of all: the owner's words are read in joined sessions
  agent-auto status [FEATURE]                   steps, who has them, what can start, why it is held
  agent-auto claim FEATURE STEP [--take SESSION | --reopen]   start a step; take it from an ended session; open a done one for a fix
  agent-auto done|fail|park FEATURE STEP TEXT   result, reason or open question; the 3rd fail of a step holds the build
  agent-auto review FEATURE SHA pass|fail --risk normal|high|data   by a session that built no step
  agent-auto hold FEATURE TEXT | resume FEATURE
  agent-auto offer FEATURE PR --branch B [--backup TEXT]   checks all, prints the notice to show the owner
  agent-auto ship FEATURE PR                    in the background: waits until the notice was shown, then the window, then lands
Switches, read from the default branch only: .agent-stack.json .auto.ship (true) and .auto.windows (seconds per risk).
Risk: normal 300 s; high (stored data's shape, login, payments, secrets) 900 s; data (deletes or rewrites stored data) 3600 s and
only with a tested backup. The reviewer names it; a migration in the change makes it at least high, a risky line in one data.
The owner's words are read from the transcripts: any word, answer or refusal after the offer holds this commit, also for a later
offer of it; only `ship N`, typed after the notice was shown, lands it. In doubt nothing ships. Exit: 0 done, 1 refused, 4 held."""
import argparse
import fcntl
import glob
import hashlib
import json
import os
import re
import subprocess
import time

from auto_proof import Watch   # installed beside this command
from auto_ready import RANK, WINDOWS, builders, die, facts, git, green, held, pull

TRIES = 3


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


def show(st):
    print(f"{st['feature']}: plan {st['plan']}" + (f", HELD: {held(st)}" if held(st) else ""))
    for k, s in st["steps"].items():
        print(f"  {k}: {s['status']}" + (f", session {s['by']}" if s.get("by") else "")
              + (f", failed {s['fails']} of {TRIES}" if s["fails"] else "") + (f": {s['text']}" if s.get("text") else ""))
    if not held(st):
        print("can start: " + (", ".join(ready(st)) or "none"))


def status(a):
    names = [a.feature] if a.feature else sorted(os.path.basename(f)[:-5] for f in glob.glob(os.path.join(folder(), "*.json")))
    for x in names:
        try:
            show(load(x))
        except SystemExit:   # a broken file is said, the other builds are still shown
            if a.feature:
                raise
    if not names:
        print("no auto build in this repo")


def init(a):
    st = {"feature": a.feature, "plan": a.plan, "sessions": [me()], "count": a.sessions, "steps": {}, "hold": None,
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


def enter(st):
    """This session takes part from now on: its owner's words count."""
    sid = me()
    if sid not in st["sessions"]:
        st["sessions"].append(sid)
    return sid


def join(a):
    with Change(a.feature) as st:
        enter(st)
    print(f"{a.feature}: {len(st['sessions'])} of {st['count']} sessions joined. Plan: {st['plan']}")


def claim(a):
    with Change(a.feature) as st:
        if why := held(st):
            die(f"held: {why}", 4)
        s, sid = step_of(st, a.step), enter(st)
        if s["status"] == "running" and s["by"] not in (sid, a.take):
            die(f"{a.step} runs in session {s['by']}: it ended? claim it with --take {s['by']}")
        if s["status"] != "running" and a.step not in ready(st) and not (a.reopen and s["status"] == "done"):
            die(f"{a.step} is {s['status']}, waits for: {', '.join(s['after']) or 'nothing'}" + (" (a fix: --reopen)" if s["status"] == "done" else ""))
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
        sid = enter(st)
        if sid in builders(st):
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
def offer(a):
    now, st = time.time(), load(a.feature)   # before all checks: no word falls between two offers
    if blind := Watch(now).read(st["sessions"]).blind:
        die(f"cannot read the transcript of session {blind[0]}: its owner's words would be missed")
    f, old, lines = facts(st, a.branch), st.get("offer") or {}, []
    if old and not old.get("landed"):
        w = Watch(old["at"]).read(st["sessions"])
        said = w.answer(old["pr"], w.shown(old["by"], old["notice"])) or old.get("no")
        if said and old["sha"] == f["sha"]:
            die(f"the owner typed ship: agent-auto ship {a.feature} {old['pr']}" if said == "ship" else
                f"held: {said}. This commit ships only with `ship {old['pr']}`: agent-auto ship {a.feature} {old['pr']}", 4)
        if said and said != "ship":
            lines = [f"You stopped the version before this one: {said}"]
    if f["risk"] == "data" and not a.backup:
        die("it deletes or rewrites stored data (" + "; ".join(f["why"][:5]) + "): make a backup, restore it once as a test, then --backup '<where, when, restore result>'")
    green(a.pr, a.branch, f)
    mins, secs = divmod(f["window"], 60)
    notice = [f"SHIP PR {a.pr} {f['sha'][:12]}: {a.feature} goes to {f['base']} and to production.",
              f"Risk {f['risk']}" + ("." if f["risk"] == "normal" else ": " + "; ".join(f["why"][:5])),
              *([f"Backup: {a.backup}"] if a.backup else []), *lines,
              f"It ships {mins} min" + (f" {secs} s" if secs else "") + " after this message, unless you write anything here or in another "
              f"session of this build. `ship {a.pr}` ships it now."]
    with Change(a.feature) as st:
        st["offer"] = {"pr": a.pr, "branch": a.branch, "sha": f["sha"], "notice": notice, "at": now, "by": enter(st), "risk": f["risk"], "window": f["window"]}
    print("Show the owner these lines, word for word, in one message:\n\n" + "\n".join(notice))
    print(f"\nStart before it, in the background: agent-auto ship {a.feature} {a.pr}")


def ship(a):
    lock = open(path_of(a.feature) + ".ship", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        die("another ship process of this build runs: wait for its result")
    o = load(a.feature).get("offer") or {}
    if o.get("pr") != a.pr or o.get("landed"):
        die(f"no open offer for PR {a.pr}: agent-auto offer first")
    if o["by"] != me():
        die("the session that made the offer ships it")
    w, begin = Watch(o["at"]), time.time()

    def look():
        """The owner's answer up to now; dies on a no, a hold, a newer offer."""
        st = load(a.feature)
        if (st.get("offer") or {}).get("at") != o["at"]:
            die("a newer offer took over: nothing shipped by this one")
        if why := held(st):
            die(f"held: {why}", 4)
        seen = w.read(st["sessions"]).shown(o["by"], o["notice"])
        said = w.answer(a.pr, seen)
        if said and said != "ship":
            with Change(a.feature) as st:
                st["offer"]["no"] = said
            die(f"{said}. Not shipped. The owner ships it with `ship {a.pr}`", 4)
        return seen, said, st

    while True:
        seen, said, st = look()
        left = (seen or time.time()) + o["window"] - time.time()
        if said or seen and left <= 0 and not w.waiting():
            break
        if not seen and time.time() > begin + 600:
            die("the notice was not shown, word for word in one message, within 10 minutes: nothing shipped")
        if left < -600:
            die("a message waits unread in a session of this build: nothing shipped")
        time.sleep(min(5, max(0.3, left)) if seen else 1)
    f = facts(st, o["branch"])   # again, last: a new commit, a hold, a switch turned off
    if f["sha"] != o["sha"]:
        die("the branch has a new commit: offer again")
    if RANK(f["risk"]) > RANK(o["risk"]):   # also after `ship N`: the owner saw another risk
        die("the risk is higher than in the notice: offer again")
    green(a.pr, o["branch"], f)
    _, said, _ = look()   # again: words written while the checks ran
    if w.waiting() and not said:
        die("a message waits unread in a session of this build: nothing shipped, run it again")
    # no wait inside the land: words written during it would not be read
    env = {**os.environ, "AGENT_FORGE_HEAD": o["sha"], "AGENT_FORGE_LAND_TIMEOUT": "0", "AGENT_FORGE_FIRST_CHECK": "0"}
    rc = subprocess.run(["agent-forge", "pr", "land", str(a.pr)], env=env).returncode
    if rc and pull(a.pr).get("state") != "merged":   # a merge can work and its clean-up fail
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
    s.add_argument("--sessions", type=int, required=True)
    s.add_argument("--hours", type=float)
    s.add_argument("steps", nargs="+")
    s = sub.add_parser("status")
    s.add_argument("feature", nargs="?")
    s.set_defaults(run=status)
    add("join", join, "feature")
    s = add("claim", claim, "feature", "step")
    s.add_argument("--take", metavar="SESSION")
    s.add_argument("--reopen", action="store_true")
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
