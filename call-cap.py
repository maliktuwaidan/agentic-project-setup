#!/usr/bin/env python3
"""agent-call-cap: PreToolUse hook on every tool. A subagent (agent_id set) may make AGENT_CALL_CAP tool calls
(default 40, 0 = off); each later call is denied with a reason that tells it to stop and report done and left.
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


def cap():
    v = os.environ.get("AGENT_CALL_CAP", "")
    return int(v) if v.isdigit() else DEFAULT


def count(agent):
    """Count this call; return the agent's calls so far, this one included."""
    d = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "agent-stack", "agent-calls")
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
    if count(agent) > limit:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                                 "permissionDecisionReason": REASON.format(cap=limit)}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:  # fails open: never blocks on its own error, never prints a traceback
        pass
    sys.exit(0)
