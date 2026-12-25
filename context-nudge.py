#!/usr/bin/env python3
"""agent-context-nudge: UserPromptSubmit, PostToolUse and PreToolUse hook. Always exits 0, silent on any problem.
Context = last assistant usage in the transcript tail. Each switch works without the others, 0 = off. State files:
$XDG_STATE_HOME/agent-context-nudge/<session_id>[.step|.kids|.plan].
UserPromptSubmit: over AGENT_CONTEXT_NUDGE (default 200000) one line: offer a fresh session first. Over AGENT_CONTEXT_BLOCK
(600000; decision 53) one block per session and per compaction. A typed `/goal <condition>` gets one line on owner-only
items (AGENT_GOAL_NUDGE). Only a typed prompt counts: a subagent's report, a scheduled turn or another session's message
starts with a tag and passes, since a block would drop it. Status notes before a typed prompt are cut first. App notes that name a session this one started add a detach line, once per started session.
PostToolUse: the reminder line on the owner's answer to a question, a detach line on the session-start tool, else in the
main session one line per 50k step past AGENT_CONTEXT_NUDGE.
PreToolUse, main session only: over AGENT_CONTEXT_GATE (250000; decision 59) an Agent, a Workflow and `agent-forge pr land`
are refused with the hand-off to a fresh session; a review agent passes (REVIEWER, REVIEW_TASK), a fork never.
ExitPlanMode over AGENT_CONTEXT_PLAN (100000) is refused once per session unless a question since the last compaction
offered a fresh session. The session-start tool gets a list of the repo's worktrees, never a refusal.
Values: 150000, 150k or 0.5M; a number from 1 to 999 means thousands; anything else counts as unset (the default)."""
import json
import os
import re
import subprocess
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
STARTED = re.compile(r"session_id\W{1,6}(local_[\w-]+)")   # "(session_id: local_<id>"; a proposed or opening session has only a task_id
KIDS = re.compile(r"(?:\bas session |\byou started \()(local_[\w-]+)")   # app notes: a clicked card, a started session's turn note
DETACH = ("Session {} started from this one: detach it in this turn (detach_session) unless a named later step in this session "
          "needs its result; if its brief does not say it reports to the owner, tell it so (token-cost section 1).")
LAND = re.compile(r"(?:^|[;&|(\n])\s*(?:rtk\s+)?agent-forge\s+pr\s+land\b")   # at a command start: a grep or echo of it passes
GATE = ("Context is {}k tokens (over {}k): no new agent, workflow or ship from this session. Hand off instead: write what is done "
        "and what is left to the plan or state file, then a fresh session that reads only that file does the rest (start_session, "
        "or hand_off_to_session), or ask the owner (wrap-up or the question tool) (token-cost section 1). A review still runs: "
        "an Agent call passes when its subagent_type holds a word starting \"review\" (pr-reviewer, code-reviewer, "
        "differential-review:...) or its description starts with \"Review\" or \"Re-review\" (also after Code, Spec, Security, "
        "Quality, Final or Branch); a fork never (token-cost section 4).")
PLAN = ("Context is {}k tokens (over {}k) and no question offered a fresh session. Every build call re-reads the whole context: "
        "a plan approved at 254k and built in the same session cost about 65M tokens. Ask the owner first (AskUserQuestion): "
        "\"Fresh session on the plan path (recommended)\" or \"Build here\". Then call ExitPlanMode again, it passes (DETAIL 2.5).")
FRESH = re.compile(r"(?i)\b(?:fresh|new)\s+(?:[\w-]+\s+)?session")
REVIEWER = re.compile(r"(?i)(?:^|[^a-z])review")   # pr-reviewer, x:code-reviewer, differential-review:...; not preview
REVIEW_TASK = re.compile(r"(?i)\s*(?:(?:code|spec|security|quality|final|branch)\s+)?(?:re-?)?review\b")   # "Re-review Task 2"; not "Fix review findings"
# shortcut: both rules trust the model's own label ("Review and fix ..." passes); the gate is a cost control, tighten if misused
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


def state_dir():
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "agent-context-nudge")


def untold(sid, ids, remember=False):
    """The ids not yet named in a detach line for this session; remember=True records them."""
    f = os.path.join(state_dir(), os.path.basename(str(sid)) + ".kids")
    try:
        seen = open(f).read().split()
    except OSError:
        seen = []
    new = [i for i in dict.fromkeys(ids) if i not in seen]
    if remember and new:
        try:
            os.makedirs(state_dir(), exist_ok=True)
            with open(f, "a") as fh:
                fh.write("".join(i + "\n" for i in new))
        except OSError:   # an unusable state dir must not drop the lines being printed
            pass
    return new


def main_session(hook):
    """Subagents (agent_id, .../subagents/ transcript) are not; agent_type alone is a main session run with --agent."""
    path = hook.get("transcript_path")
    return bool(path) and not hook.get("agent_id") and "/subagents/" not in path


def gate(hook, limit):
    """PreToolUse: the refusal dict for a dispatch or ship tail in the main session over limit, else None."""
    name, inp = hook.get("tool_name"), hook.get("tool_input")
    inp = inp if isinstance(inp, dict) else {}   # a malformed input is judged as empty: an Agent is refused, not passed
    cmd, kind, desc = inp.get("command"), str(inp.get("subagent_type") or "").lower(), str(inp.get("description") or "")
    if name not in ("Agent", "Workflow") and not (name == "Bash" and isinstance(cmd, str) and LAND.search(cmd)):
        return None
    if name == "Agent" and kind != "fork" and (REVIEWER.search(kind) or REVIEW_TASK.match(desc)):   # reviews are never cut
        return None
    ctx = context_tokens(hook["transcript_path"]) if main_session(hook) else None
    if ctx is None or ctx <= limit:
        return None
    return deny(GATE.format(ctx // 1000, limit // 1000))


def deny(why):
    return {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": why}}


def fresh_offered(path):
    """True when a question since the last compaction had an option naming a fresh or new session."""
    hit = False
    with open(path, "rb") as f:
        for raw in f:
            if b"compact_boundary" not in raw and b"AskUserQuestion" not in raw:
                continue
            try:
                rec = json.loads(raw)
                if rec["type"] == "system" and rec.get("subtype") == "compact_boundary":
                    hit = False
                elif rec["type"] == "assistant":
                    hit = hit or any(FRESH.search(f"{o.get('label')}. {o.get('description')}") for c in rec["message"]["content"]
                                     if c.get("name") == "AskUserQuestion" for q in c["input"]["questions"] for o in q["options"])
            except Exception:   # a cut line or another shape is no offer
                continue
    return hit


def plan_gate(hook, limit):
    """ExitPlanMode: one refusal per session over limit when no fresh session was offered, else None."""
    path, sid = hook.get("transcript_path"), hook.get("session_id")
    ctx = context_tokens(path) if limit > 0 and sid and main_session(hook) else None
    if ctx is None or ctx <= limit or fresh_offered(path):
        return None
    os.makedirs(state_dir(), exist_ok=True)
    # "x" fails (refused before, or no state dir): the handler around main() lets the call pass
    open(os.path.join(state_dir(), os.path.basename(str(sid)) + ".plan"), "x").close()
    return deny(PLAN.format(ctx // 1000, limit // 1000))


def worktrees(hook):
    """PreToolUse on the session-start tool: a line per worktree of the target repo when it has more than one, else None."""
    d = os.path.expanduser(str((hook.get("tool_input") or {}).get("cwd") or hook.get("cwd") or ""))
    if not d:
        return None
    git = lambda *a: subprocess.run(["git", "-C", d, *a], capture_output=True, text=True, timeout=4).stdout  # noqa: E731
    trees, cur = [], {}
    for line in git("worktree", "list", "--porcelain").splitlines() + [""]:
        if line:
            k, _, v = line.partition(" ")
            cur[k] = v
            continue
        if cur.get("HEAD") and "prunable" not in cur:   # a bare repo has no HEAD; a removed folder is prunable
            trees.append(cur)
        cur = {}
    if len(trees) < 2:
        return None
    subj = dict(s.split(" ", 1) for s in git("log", "--no-walk", "--format=%H %s", *{t["HEAD"] for t in trees}).splitlines() if " " in s)
    rows = [f"- {t['worktree']}: {t.get('branch', 'detached').replace('refs/heads/', '')}, last commit: {subj.get(t['HEAD'], '?')}"
            for t in trees[:15]]
    return ("Open worktrees of this repo; if one already holds this task, message or resume its session instead of starting "
            "a second one:\n" + "\n".join(rows) + (f"\n(and {len(trees) - 15} more)" if len(trees) > 15 else ""))


def block_now(sid, path):
    """True for the first block of a session and the first after a compaction; False when the state dir is unusable."""
    d = state_dir()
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
    """Any tool call in the main session: one line per 50k step past limit."""
    path, sid = hook.get("transcript_path"), hook.get("session_id")
    if not sid or not main_session(hook):
        return
    ctx = context_tokens(path)
    if ctx is None:
        return
    d = state_dir()
    f =os.path.join(d, os.path.basename(str(sid)) + ".step")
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
    cap = limit_of("AGENT_CONTEXT_GATE", 250000)
    who = "fresh session (start_session; agents are refused here)" if 0 < cap < ctx else "fresh agent"
    msg = (f"Context is {ctx // 1000}k tokens (over {limit // 1000}k). Hand the rest of this task to a {who} with a "
           "done-and-left note: what is done, what is left, the uncommitted state.")
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": msg}}))


def main():
    limit, block = limit_of("AGENT_CONTEXT_NUDGE", 200000), limit_of("AGENT_CONTEXT_BLOCK", 600000)
    hook = json.load(sys.stdin)
    if hook.get("hook_event_name") == "PreToolUse":
        cap = limit_of("AGENT_CONTEXT_GATE", 250000)
        r = gate(hook, cap) if cap > 0 else None
        if hook.get("tool_name") == "ExitPlanMode":
            r = plan_gate(hook, limit_of("AGENT_CONTEXT_PLAN", 100000))
        line = worktrees(hook) if not r and hook.get("tool_name") == START else None
        if line:
            r = {"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": line}}
        if r:
            print(json.dumps(r))
        return
    prompt, event = hook.get("prompt"), "PostToolUse" if hook.get("hook_event_name") == "PostToolUse" else "UserPromptSubmit"
    sid = hook.get("session_id")
    if event == "PostToolUse" and hook.get("tool_name") == START:   # result shape unknown (text, blocks, object): match its JSON
        m = STARTED.search(json.dumps(hook.get("tool_response")))
        if limit > 0 and m:
            if sid:
                untold(sid, [m[1]], remember=True)   # its first note then adds no second line
            print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": DETACH.format(m[1])}}))
        return
    if event == "PostToolUse" and hook.get("tool_name") != "AskUserQuestion":
        if limit > 0:
            in_turn(hook, limit)
        return
    if event == "PostToolUse":
        prompt = None  # an answer is no prompt: no typed test, no goal line
    kids = []
    if isinstance(prompt, str):
        notes = NOTES.match(prompt)
        if notes and limit > 0 and sid:
            kids = untold(sid, KIDS.findall(notes[0]))
        prompt = prompt[notes.end():] if notes else prompt
        if NOT_TYPED.match(prompt) or notes and (not prompt.strip() or APP.search(prompt)):   # a tag, or notes with nothing typed after them
            if kids:   # a side-session note: the detach line only, never a reminder or a block
                untold(sid, kids, remember=True)
                print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": "\n".join(DETACH.format(k) for k in kids)}}))
            return
    msgs = [DETACH.format(k) for k in kids]
    if os.environ.get("AGENT_GOAL_NUDGE") != "0" and isinstance(prompt, str) and GOAL.match(prompt):
        msgs.append(GOAL_MSG)
    try:
        r = reminder(hook, limit, block, event == "PostToolUse")
    except Exception:  # an unreadable transcript must not drop the goal line
        r = None
    if isinstance(r, dict):  # the block stands alone: the owner resends the prompt
        print(json.dumps(r))
        return
    if r:
        msgs.append(r)
    if kids:
        untold(sid, kids, remember=True)
    if msgs:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": "\n".join(msgs)}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:  # an observer never blocks and never prints a traceback
        pass
    sys.exit(0)
