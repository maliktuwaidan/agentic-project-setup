#!/usr/bin/env python3
"""agent-context-nudge: UserPromptSubmit hook. Over AGENT_CONTEXT_NUDGE tokens (default 150000, 0 = off) of
context, adds one line telling the model to offer a fresh session first. Observer: always exits 0, silent on
any problem. Context = last assistant usage in the transcript tail (input + cache read + cache creation).
Over AGENT_CONTEXT_BLOCK (default 300000, 0 = off) the first prompt of a session (session_id) is blocked once,
with a reason to start fresh or resend; a marker file under $XDG_STATE_HOME/agent-context-nudge/ records it."""
import json
import os
import sys

TAIL = 256 * 1024


def context_tokens(path):
    with open(path, "rb") as f:
        size = f.seek(0, 2)
        f.seek(max(0, size - TAIL))
        lines = f.read().split(b"\n")
    if size > TAIL:
        lines = lines[1:]  # the first line is cut mid-record
    for raw in reversed(lines):
        try:
            rec = json.loads(raw)
            u = rec["message"]["usage"]
            if rec["type"] == "assistant" and u:
                return sum(int(u.get(k) or 0) for k in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
        except (ValueError, KeyError, TypeError, AttributeError):
            continue
    return None


def first_block(sid):
    """True once per session: creates the marker file; False when it exists (or the state dir is unusable)."""
    d = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "agent-context-nudge")
    try:
        os.makedirs(d, exist_ok=True)
        os.close(os.open(os.path.join(d, os.path.basename(sid)), os.O_CREAT | os.O_EXCL | os.O_WRONLY))
        return True
    except OSError:
        return False


def main():
    limit = int(os.environ.get("AGENT_CONTEXT_NUDGE") or 150000)
    if limit <= 0:
        return
    hook = json.load(sys.stdin)
    ctx = context_tokens(hook["transcript_path"])
    if ctx is None or ctx <= limit:
        return
    block = int(os.environ.get("AGENT_CONTEXT_BLOCK") or 300000)
    sid = hook.get("session_id")
    if block > 0 and ctx > block and sid and first_block(str(sid)):
        print(json.dumps({"decision": "block", "reason": (
            f"Context is {ctx // 1000}k tokens (over {block // 1000}k). Start a fresh session (/clear, or a new "
            "session that reads only the state or plan file), or send the prompt again to continue here.")}))
        return
    msg = (f"Context is {ctx // 1000}k tokens (over {limit // 1000}k). If the previous request is wrapped up, "
           "offer a fresh session (/clear or a new session reading only the state or plan file) "
           "before taking this one (token-cost section 1).")
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "additionalContext": msg}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:  # an observer never blocks and never prints a traceback
        pass
    sys.exit(0)
