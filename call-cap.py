#!/usr/bin/env python3
"""agent-call-cap: PreToolUse hook on every tool. A subagent (agent_id set) may make AGENT_CALL_CAP tool calls
(default 40, 0 = off); each later call is denied with a reason that tells it to stop and report done and left.
Call cap-8 (cap over 8 only) is allowed with a context line that warns it: 8 left, write the report and commit now.
That call and call cap-15 also count the uncommitted files in the agent's git folder (of its last edit, else the cwd):
agents stopped by the cap had left finished work uncommitted.
The harness's report call (SubagentHandback) is never counted or denied: where a harness has that tool, only that
call reaches the caller and a text-only ending is dropped, so a cap that refused it lost the report.
Why a hook: the agent file's maxTurns counts model turns, and parallel tool calls in one reply are one turn, so
an agent with maxTurns 60 ran 89 tool calls in 51 turns. The main session is never counted.
State: one file per agent_id under $XDG_STATE_HOME/agent-stack/agent-calls/, one byte appended per call (an
O_APPEND write is atomic, so parallel calls are not lost); the count is the file size. The count covers the
agent's whole life, resumes included. Files older than 7 days are pruned when a new agent starts.
Fails open: missing or unusable state, bad input or any error allows the call, silently."""
import json
import os
import re
import sys
import time

DEFAULT = 40
HANDBACK = "SubagentHandback"
REASON = ("Tool-call cap: you have made {cap} tool calls (AGENT_CALL_CAP). Stop the work now: your next step is your "
          "report, what is done, what is left and what is uncommitted, with files and lines, and the last check's "
          "result. Send it with the SubagentHandback call when you have that tool (it is never refused); "
          "otherwise write it as your reply. A fresh agent continues from that report.")
WARN_AT = 8
WARN = ("Tool call {n} of {cap} (AGENT_CALL_CAP): 8 left, write the report and commit now. Commit only what passes; "
        "your last action is your report: the SubagentHandback call when you have that tool (it is never refused).")
FILES_AT = 15
EDITS = ("Edit", "Write", "NotebookEdit")


def cap():
    v = os.environ.get("AGENT_CALL_CAP", "")
    return int(v) if v.isdigit() else DEFAULT


def state_dir():
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "agent-stack", "agent-calls")


def count(agent):
    """Count this call; return the agent's calls so far, this one included."""
    d = state_dir()
    os.makedirs(d, exist_ok=True)
    fd = os.open(os.path.join(d, agent), os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    try:
        os.write(fd, b".")
        n = os.fstat(fd).st_size
    finally:
        os.close(fd)
    if n == 1:   # a new agent: prune old counters
        old = time.time() - 7 * 86400
        for f in os.scandir(d):
            if f.is_file() and f.stat().st_mtime < old:
                os.unlink(f.path)
    return n


def toplevel(d):
    """The nearest folder at or above d that has a .git, or None: a few stat calls, no process."""
    d = os.path.realpath(d)
    while not os.path.lexists(os.path.join(d, ".git")):
        d, below = os.path.dirname(d), d
        if d == below:
            return None
    return d


def note_repo(note, hook):
    """Keep the git folder of the agent's last edited file in <agent>.dir (an agent id has no dot); written on change only."""
    try:
        given = hook.get("tool_input") or {}
        path = given.get("file_path") or given.get("notebook_path")
        top = path and toplevel(os.path.dirname(os.path.join(hook.get("cwd") or "/", path)))
        if top and top != read_note(note):   # a scratch file outside git does not replace the work folder
            with open(os.open(note, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
                f.write(os.fsencode(top))
    except Exception:  # only a hint: its error must not reach main(), where it would drop the refusal
        pass


def read_note(note):
    try:
        with open(note, "rb") as f:
            return os.fsdecode(f.read())
    except OSError:
        return ""


def uncommitted(note, cwd):
    """"N files uncommitted in <folder name>; ..." for the agent's folder, or "" (clean, not a repo, any error).
    git status is read-only here and runs no program the repo's config names: core.fsmonitor is off, each filter driver
    (clean, process, required) is blanked, submodules are skipped, no optional lock = no index write and so no
    post-index-change hook, GIT_NO_LAZY_FETCH = no fetch in a partial clone. What remains: git before 2.45 ignores that
    last one, and a filter added between the two git calls would run. A blanked filter can count a touched file as changed."""
    try:
        import subprocess   # here, not at the top: it would slow every call
        top = read_note(note)
        if not top or not os.path.lexists(os.path.join(top, ".git")):
            top = cwd and toplevel(cwd)
        if not top:
            return ""
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        env["GIT_NO_LAZY_FETCH"] = "1"
        env["LC_ALL"] = "C"   # bytes, not characters: in a UTF-8 locale --get-regexp skips a driver name that is not UTF-8
        end = time.monotonic() + 2   # for both git calls together; the hook's own timeout is 5 s

        def git(*args):
            return subprocess.run(["git", "--no-optional-locks", "-c", "core.fsmonitor=false", "-C", top, *args], env=env,
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                  timeout=max(0.01, end - time.monotonic()))
        got = git("config", "-z", "--name-only", "--get-regexp", r"^filter\..*\.(clean|process|required)$")
        if got.returncode not in (0, 1):   # 1 = no filter driver
            return ""
        keys = {k.rpartition(b".")[0] + end_ for k in got.stdout.split(b"\0") if k for end_ in (b".clean", b".process", b".required")}
        for i, k in enumerate(keys):   # by env, not -c: a driver name may hold a "="
            env[f"GIT_CONFIG_KEY_{i}"], env[f"GIT_CONFIG_VALUE_{i}"] = os.fsdecode(k), ""
        env["GIT_CONFIG_COUNT"] = str(len(keys))
        got = git("status", "--short", "--no-branch", "--no-renames", "--untracked-files=normal", "--ignore-submodules=all")
        n = got.stdout.count(b"\n") if got.returncode == 0 else 0
        name = "".join(c if c.isprintable() else "?" for c in os.path.basename(top))[:80]   # the repo's text, shown to an agent
        return n and (f"{n} file{'s' * (n > 1)} uncommitted in {name}; "
                      "if they are yours, commit what passes now.") or ""
    except Exception:  # no git, a timeout, an unreadable folder: the call and the 8-left line go on without it
        return ""


def main():
    limit = cap()
    if limit <= 0:
        return
    hook = json.load(sys.stdin)
    agent = hook.get("agent_id")
    if not isinstance(agent, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", agent):
        return   # main session, or an id that is not a safe file name
    if hook.get("tool_name") == HANDBACK:
        return   # the report call
    n = count(agent)
    note = os.path.join(state_dir(), agent + ".dir")
    if hook.get("tool_name") in EDITS:
        note_repo(note, hook)
    text = ""
    # shortcut: an exact match, so parallel calls that read the same count can skip or repeat this advisory line (the deny uses >); a "warned" marker file if that is seen
    if limit > WARN_AT and n == limit - WARN_AT:
        text = f"{WARN.format(n=n, cap=limit)} {uncommitted(note, hook.get('cwd'))}".rstrip()
    elif limit > FILES_AT and n == limit - FILES_AT:
        files = uncommitted(note, hook.get("cwd"))
        text = files and f"Tool call {n} of {limit} (AGENT_CALL_CAP): {files}"
    elif n > limit:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                                 "permissionDecisionReason": REASON.format(cap=limit)}}))
    if text:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": text}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:  # fails open: never blocks on its own error, never prints a traceback
        pass
    sys.exit(0)
