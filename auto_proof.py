"""auto_proof: what agent-auto takes as proof before a ship (decision 71): the notice stood in the conversation, what the owner
typed after it (both from the session transcript), and which lines of a migration can delete or rewrite stored data."""
import datetime
import glob
import json
import os
import re

MIGRATION = re.compile(r"(?i)(^|/)(migrations?|migrate|alembic|versions)/|\.sql$")
# a column named deleted_at and a foreign key's on delete rule add nothing risky by their name; "delete" alone stays risky
SAFE_WORDS = re.compile(r"(?i)\b(is_)?deleted(_(at|by|on))?\b|\bon_delete\b\s*(=>|:|=)\s*[\w.:]*|\bon delete (cascade|restrict|no action|set null|set default)\b")
RISKY = re.compile(r"(?i)drop|truncat|delet|remov|renam|\bupdate\b|modify|execut|run_?(sql|python)|alter_?\s*(column|field|type)|change_?column|\breplace\b")
TAGGED = re.compile(r"\s*<[a-z][\w-]*[\s>/]")   # <task-notification>, <cross-session-message ...>: app text


def migrations(diff):
    """Migration files the diff touches, a deleted or renamed one too."""
    names = re.findall(r"(?m)^diff --git a/.* b/(.*)$", diff)
    return [n for n in dict.fromkeys(names) if MIGRATION.search(n)]


def risky(diff):
    """Lines a migration adds that can delete or rewrite stored data. shortcut: words, not a parser, so a harmless one can wait
    an hour; a data change outside a migration is the reviewer's to name (agent-auto review --risk data)."""
    out, name = [], ""
    for line in diff.splitlines():
        if line.startswith("+++ "):
            name = line[6:]
        elif line.startswith("+") and MIGRATION.search(name) and RISKY.search(SAFE_WORDS.sub("", line)):
            out.append(f"{name}: {line[1:].strip()[:100]}")
    return out


def records(sid):
    """Records of a session's transcript; None when it cannot be found or read."""
    root = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    hits = glob.glob(os.path.join(root, "projects", "*", sid + ".jsonl"))
    if len(hits) != 1:
        return None
    out = []
    try:
        with open(hits[0], encoding="utf-8", errors="replace") as f:
            for line in f:
                try:
                    d = json.loads(line)
                    d["at"] = datetime.datetime.fromisoformat(d["timestamp"].replace("Z", "+00:00")).timestamp()
                    out.append(d)
                except (ValueError, KeyError, TypeError, AttributeError):   # a half-written last line, a record with no time
                    continue
    except OSError:
        return None
    return out


def words(c):
    return c if isinstance(c, str) else "\n".join(str(b.get("text", "")) for b in c or [] if isinstance(b, dict) and b.get("type") == "text")


def shown(sid, mark, since):
    """Time the notice stood in a message of this session, or None."""
    return next((d["at"] for d in records(sid) or [] if d["at"] >= since and d.get("type") == "assistant" and not d.get("isSidechain")
                 and mark in words((d.get("message") or {}).get("content"))), None)


def typed(sid, since):
    """(time, text, sure) of each owner message after since. sure: the app marked it as typed. In doubt it is the owner's: that holds."""
    recs, out = records(sid), []
    if recs is None:
        return None
    for d in recs:
        q = d.get("attachment") or {}
        if d["at"] < since:
            continue
        if d.get("type") == "user" and not d.get("isMeta") and not d.get("isCompactSummary") and not d.get("isSidechain"):
            c, origin = (d.get("message") or {}).get("content"), (d.get("origin") or {}).get("kind")
            if isinstance(c, list) and any(isinstance(b, dict) and b.get("type") == "tool_result" for b in c):
                continue
        elif q.get("type") == "queued_command":   # sent while the agent was busy
            c, origin = q.get("prompt"), (q.get("origin") or {}).get("kind")
        else:
            continue
        text = re.sub(r"(?s)<system-reminder>.*?</system-reminder>", "", words(c)).strip()
        if origin == "human" or not origin and not TAGGED.match(words(c)):
            out.append((d["at"], text, origin == "human"))
    return out
