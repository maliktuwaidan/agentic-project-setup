"""auto_proof: what agent-auto takes as proof before a ship (decision 71): the notice stood in the conversation, what the owner
wrote, clicked or refused after it. Both come from the session transcripts."""
import datetime
import glob
import json
import os
import re

# text the app puts around or instead of a typed message; anything else in an unmarked record counts as the owner's
APP = re.compile(r"(?s)<(system-reminder|task-notification|cross-session-message|side-sessions-event|agent-message|artifact-view-context"
                 r"|artifact-content-authored-by-others|user-prompt-submit-hook|local-command-(?:caveat|stdout|stderr))\b[^>]*(?:/>|>.*?</\1>)")
WANTED = (b'"user"', b'"assistant"', b'"human"', b"queued_command", b"queue-operation")


def words(c):
    return c if isinstance(c, str) else "\n".join(str(b.get("text", "")) for b in c or [] if isinstance(b, dict) and b.get("type") == "text")


def plain(text):
    """Without Markdown marks and line breaks: the notice may be shown bold or quoted."""
    return re.sub(r"[*_`>#\s]+", " ", text).strip()


def owner(d):
    """(text, sure) when a record holds the owner's words or refusal, else None. sure: the app marked it as typed. In doubt it is
    the owner's, not sure: that holds a ship and never approves one."""
    a, c, kind = d.get("attachment") or {}, (d.get("message") or {}).get("content"), (d.get("origin") or {}).get("kind")
    if d.get("type") == "attachment" and a.get("type") == "queued_command":   # sent while the agent was busy
        c, kind = a.get("prompt"), (a.get("origin") or {}).get("kind")
    elif d.get("type") != "user" or d.get("isMeta") or d.get("isCompactSummary") or d.get("isSidechain"):
        return None
    elif isinstance(c, list) and any(isinstance(b, dict) and b.get("type") == "tool_result" for b in c):
        res, pd = d.get("toolUseResult"), d.get("permissionDecision") or {}
        if isinstance(res, dict) and res.get("answers"):
            return "answered a question: " + json.dumps(res["answers"], ensure_ascii=False)[:200], False
        if str(pd.get("source")).startswith("user") and pd.get("decision") != "accept":
            return "refused a call", False
        return None
    text = APP.sub("", words(c)).strip()
    if kind == "human":
        return text or "(no text)", bool(text)
    return (text, False) if not kind and text else None


class Watch:
    """The transcripts of some sessions from a time on. read() takes only what is new since the last read()."""

    def __init__(self, since):
        self.since, self.at, self.said, self.shows, self.queue, self.blind = since, {}, [], [], {}, []

    def read(self, sids):
        root, self.blind = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude"), []
        for sid in sids:
            files = glob.glob(os.path.join(root, "projects", "*", sid + ".jsonl"))
            try:
                for f in files:
                    self.one(sid, f)
            except OSError:
                files = []
            if not files:
                self.blind.append(sid)
        return self

    def one(self, sid, path):
        pos, last = self.at.get(path, (0, self.since))
        with open(path, "rb") as f:
            if os.fstat(f.fileno()).st_size < pos:   # written anew: read it again, a word counted twice does no harm
                pos = 0
            f.seek(pos)
            for raw in f:
                if not raw.endswith(b"\n"):   # still being written
                    break
                pos += len(raw)
                if any(w in raw for w in WANTED):
                    last = self.record(sid, path, raw, last)
        self.at[path] = pos, last

    def record(self, sid, path, raw, last):
        try:
            d = json.loads(raw.decode("utf-8", "replace"))
            if not isinstance(d, dict):
                return last
        except ValueError:
            if b'"human"' in raw:   # a broken line that names the owner
                self.said.append((last, "(a broken record)", False))
            return last
        try:
            t = datetime.datetime.fromisoformat(d["timestamp"].replace("Z", "+00:00"))
            last = (t if t.tzinfo else t.replace(tzinfo=datetime.timezone.utc)).timestamp()
        except (KeyError, ValueError, AttributeError):   # no time: that of the record before it
            pass
        if last < self.since:
            return last
        if d.get("type") == "queue-operation":   # a message that waits has no record of its own yet
            n = self.queue.get(path, 0)
            self.queue[path] = n + 1 if d.get("operation") == "enqueue" else 0 if d.get("operation") == "popAll" else max(0, n - 1)
        elif d.get("type") == "assistant" and not d.get("isSidechain"):
            self.shows.append((sid, last, plain(words((d.get("message") or {}).get("content")))))
        elif o := owner(d):
            self.said.append((last, *o))
        return last

    def shown(self, sid, notice):
        """When one message of this session held the whole notice, or None."""
        want = [plain(x) for x in notice]
        return next((at for s, at, text in self.shows if s == sid and all(x in text for x in want)), None)

    def waiting(self):
        return any(self.queue.values())

    def answer(self, pr, seen):
        """'ship', the reason to hold, or None for silence. The last word counts; `ship N` only after the notice was seen."""
        yes = [(at, bool(sure and re.fullmatch(rf"(?i)ship\s+#?{pr}[.!]?", text)), text) for at, text, sure in self.said]
        if yes:
            at, ship, text = max(yes, key=lambda x: (x[0], not x[1]))   # at the same time: the no
            if ship and seen and at >= seen:
                return "ship"
            return f"the owner wrote: {text[:200]}" + (" (before the notice was shown)" if ship else "")
        return f"cannot read the transcript of session {self.blind[0]}" if self.blind else None
