#!/usr/bin/env python3
"""agent-context-nudge: UserPromptSubmit hook. Over AGENT_CONTEXT_NUDGE tokens (default 150000, 0 = off) of
context, adds one line telling the model to offer a fresh session first. Observer: always exits 0, silent on
any problem. Context = last assistant usage in the transcript tail (input + cache read + cache creation)."""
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


def main():
    limit = int(os.environ.get("AGENT_CONTEXT_NUDGE") or 150000)
    if limit <= 0:
        return
    ctx = context_tokens(json.load(sys.stdin)["transcript_path"])
    if ctx is None or ctx <= limit:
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
