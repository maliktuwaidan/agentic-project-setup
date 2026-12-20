#!/usr/bin/env python3
"""agent-context-nudge: UserPromptSubmit and PostToolUse hook. Over AGENT_CONTEXT_NUDGE tokens (default 200000, 0 = off) of
context, adds one line telling the model to offer a fresh session first. Observer: always exits 0, silent on
any problem. A typed `/goal <condition>` prompt gets one line on owner-only items, at any context size
(AGENT_GOAL_NUDGE=0 = off). Context = last assistant usage in the transcript tail (input + cache read + cache creation).
Over AGENT_CONTEXT_BLOCK (default 600000, 0 = off; decision 53) the first prompt of a session (session_id) is blocked once,
and once more after each compaction, with a reason to start fresh or resend; a marker file under
$XDG_STATE_HOME/agent-context-nudge/ holds the transcript size at that block. Each switch works without the other.
Only a prompt the owner typed counts: Claude Code also runs this hook for a background subagent's report, a scheduled
or /loop turn and a message from another session, whose prompt starts with a tag (<task-notification ...); those
pass in silence, since a block would drop the report. Status notes the app puts before a typed prompt (<system-reminder>
blocks) are cut first: what follows them decides. Also wired as PostToolUse on the question tool: the owner's answer
gets the reminder line, never the block or the goal line. As PostToolUse on the session-start tool: one detach line when
a session started, at any context size, nothing else (AGENT_CONTEXT_NUDGE=0 = off). As PostToolUse on any other tool,
in the main session only: one line per 50k step past the limit, to hand the rest to a fresh agent (a .step file per session). Values: 150000, 150k or 0.5M; a number from 1 to 999 means thousands; anything else counts as unset (the default)."""
import json
import os
import re
import sys

TAIL = 256 * 1024
GOAL = re.compile(r"(?i)\s*/goal[ \t]+(?!clear\b)\S")   # a typed /goal with a condition; AGENT_GOAL_NUDGE=0 turns the line off
GOAL_MSG = ('Goal set: before other work, name each done-condition item only the owner can judge (their own look, a word like '
            '"intuitive") and ask the owner to restate it as one the session can prove. When only an owner answer is left, '
            'ask it with the question tool and keep the turn open (token-cost gotchas, /goal).')
NOT_TYPED = re.compile(r"\s*<[a-z][\w-]*[\s>/]")   # <task-notification>, <cross-session-message ...>: not typed by the owner
NOTES = re.compile(r"(?s)(?:\s*<system-reminder>.*?</system-reminder>)+")   # app status notes before a typed prompt (linked sessions)
APP = re.compile(r"</system-reminder>|<(side-sessions-event|task-notification|cross-session-message)\b")   # after the notes: still app text (a note that quotes a closing tag)
START = "mcp__ccd_session__start_session"
STARTED = re.compile(r"session_id\W{1,6}local_\w")   # "(session_id: local_<id>"; a proposed or opening session has only a task_id
DETACH = ("Session started: detach it in this turn (detach_session) unless a named later step in this session needs its result; "
          "if its brief does not say it reports to the owner, tell it so (token-cost section 1).")
# shortcut: an app message of notes plus plain text (a session's first brief, a restart notice) counts as typed, tighten if one is blocked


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


def limit_of(name, default):
    m = re.fullmatch(r"(\d+(?:\.\d+)?)([km]?)", re.sub(r"[\s_,]", "", os.environ.get(name, "")).lower())
    if not m:
        return default
    n = float(m[1]) * {"": 1, "k": 1000, "m": 1000000}[m[2]]
    return int(n * 1000 if not m[2] and 1 <= n < 1000 else n)


def compacted_since(path, offset):
    """True when the transcript has a compaction record after this byte offset."""
    with open(path, "rb") as f:
        f.seek(offset)
        for raw in f:
            if b"compact_boundary" in raw:   # cheap test first; text that only quotes the word is not a record
                try:
                    rec = json.loads(raw)
                    if rec.get("type") == "system" and rec.get("subtype") == "compact_boundary":
                        return True
                except (ValueError, AttributeError):
                    continue
    return False


def block_now(sid, path):
    """True for the first block of a session and the first after a compaction; False when the state dir is unusable."""
    d = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "agent-context-nudge")
    marker = os.path.join(d, os.path.basename(sid))
    try:
        os.makedirs(d, exist_ok=True)
        if os.path.exists(marker):
            with open(marker) as f:
                seen = f.read().strip()   # empty: a marker from before this version
            if not compacted_since(path, int(seen) if seen.isdigit() else 0):
                return False
        with open(marker, "w") as f:
            f.write(str(os.path.getsize(path)))
        return True
    except OSError:
        return False


def reminder(hook, limit, block, answer=False):
    """The block dict, the reminder text, or None. answer: the owner's answer to a question, never blocked."""
    if limit <= 0 and block <= 0:
        return None
    ctx = context_tokens(hook["transcript_path"])
    if ctx is None:
        return None
    sid = hook.get("session_id")
    if not answer and block > 0 and ctx > block and sid and block_now(str(sid), hook["transcript_path"]):
        return {"decision": "block", "reason": (
            f"Context is {ctx // 1000}k tokens (over {block // 1000}k). Start a fresh session (/clear, or a new "
            "session that reads only the state or plan file), or send the prompt again to continue here.")}
    if limit <= 0 or ctx <= limit:
        return None
    fresh = "offer a fresh session (/clear or a new session reading only the state or plan file)"
    return (f"Context is {ctx // 1000}k tokens (over {limit // 1000}k). "
            + (f"If this answer starts build or release work, {fresh} before starting it" if answer
               else f"If the previous request is wrapped up, {fresh} before taking this one")
            + "; a session started for the next request is detached and reports to the owner (token-cost section 1).")


def in_turn(hook, limit):
    """Any tool call in the main session: one line per 50k step past limit. Subagents (agent_id, .../subagents/ transcript) never;
    agent_type alone is a main session run with --agent."""
    path, sid = hook.get("transcript_path"), hook.get("session_id")
    if hook.get("agent_id") or not sid or not path or "/subagents/" in path:
        return
    ctx = context_tokens(path)
    if ctx is None:
        return
    d = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "agent-context-nudge")
    f = os.path.join(d, os.path.basename(str(sid)) + ".step")
    try:
        if ctx < limit:   # under the limit (after a compaction): re-arm, the next line comes at the limit
            if os.path.exists(f):
                os.remove(f)
            return
        step = (ctx - limit) // 50000
        os.makedirs(d, exist_ok=True)
        try:
            last = int(open(f).read())
        except (OSError, ValueError):   # none, or cut by a timeout: remind and rewrite
            last = None
        if step == last:
            return
        with open(f, "w") as fh:
            fh.write(str(step))
    except OSError:
        return
    msg = (f"Context is {ctx // 1000}k tokens (over {limit // 1000}k). Hand the rest of this task to a fresh agent with a "
           "done-and-left note: what is done, what is left, the uncommitted state.")
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": msg}}))


def main():
    limit, block = limit_of("AGENT_CONTEXT_NUDGE", 200000), limit_of("AGENT_CONTEXT_BLOCK", 600000)
    hook = json.load(sys.stdin)
    prompt, event = hook.get("prompt"), "PostToolUse" if hook.get("hook_event_name") == "PostToolUse" else "UserPromptSubmit"
    if event == "PostToolUse" and hook.get("tool_name") == START:   # result shape unknown (text, blocks, object): match its JSON
        if limit > 0 and STARTED.search(json.dumps(hook.get("tool_response"))):
            print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": DETACH}}))
        return
    if event == "PostToolUse" and hook.get("tool_name") != "AskUserQuestion":
        if limit > 0:
            in_turn(hook, limit)
        return
    if event == "PostToolUse":
        prompt = None  # an answer is no prompt: no typed test, no goal line
    if isinstance(prompt, str):
        notes = NOTES.match(prompt)
        prompt = prompt[notes.end():] if notes else prompt
        if NOT_TYPED.match(prompt) or notes and (not prompt.strip() or APP.search(prompt)):   # a tag, or notes with nothing typed after them
            return
    msgs = [GOAL_MSG] if os.environ.get("AGENT_GOAL_NUDGE") != "0" and isinstance(prompt, str) and GOAL.match(prompt) else []
    try:
        r = reminder(hook, limit, block, event == "PostToolUse")
    except Exception:  # an unreadable transcript must not drop the goal line
        r = None
    if isinstance(r, dict):  # the block stands alone: the owner resends the prompt
        print(json.dumps(r))
        return
    if r:
        msgs.append(r)
    if msgs:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": "\n".join(msgs)}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:  # an observer never blocks and never prints a traceback
        pass
    sys.exit(0)
