"""auto_proof: what agent-auto takes as proof before a ship (decision 71): the notice stood in the conversation, what the owner
wrote, clicked or refused after it. Both come from the session transcripts."""
import datetime
import fcntl
import glob
import json
import os
import re

# text the app puts around or instead of a typed message; anything else in an unmarked record counts as the owner's
APP = re.compile(r"(?s)<(system-reminder|task-notification|cross-session-message|side-sessions-event|agent-message|artifact-view-context"
                 r"|artifact-content-authored-by-others|user-prompt-submit-hook|local-command-(?:caveat|stdout|stderr))\b[^>]*(?:/>|>.*?</\1>)")
OTHERS = ("task-notification", "peer")   # marks of records that are not the owner's; an unknown mark counts as the owner's
BRIEF = re.compile(r"(Background|Task) \(from the session that started this")   # the first record of a session another one started
NO = re.compile(r"(?i)the user said:|user doesn't want to proceed|user rejected")
WANTED = (b'"user"', b'"assistant"', b'"human"', b"queued_command", b"queue-operation")


def stopped(folder, keys, no=None):
    """The owner's no to a version, kept for the whole repo: it outlives offers, builds, empty commits and rebases. no: adds one."""
    path = os.path.join(folder, "stopped")
    with open(path + ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            with open(path) as f:
                known = json.load(f)
        except FileNotFoundError:
            known = {}
        if no:
            known.update((k, no) for k in keys)
            with open(path + ".tmp", "w") as f:
                json.dump(known, f, indent=1)
            os.replace(path + ".tmp", path)
    return next((known[k] for k in keys if k in known), None)


def words(c):
    return c if isinstance(c, str) else "\n".join(str(b.get("text", "")) for b in c or [] if isinstance(b, dict) and b.get("type") == "text")


def plain(text):
    """Without Markdown marks and line breaks: the notice may be shown bold or quoted."""
    return re.sub(r"\s+", " ", re.sub(r"[*_`>#]+", "", text)).strip()


def owner(d):
    """(text, sure) when a record holds the owner's words or refusal, else None. sure: the app marked it as typed. In doubt it is
    the owner's, not sure: that holds a ship and never approves one."""
    a, c, kind = d.get("attachment") or {}, (d.get("message") or {}).get("content"), (d.get("origin") or {}).get("kind")
    if d.get("type") == "attachment" and a.get("type") == "queued_command":   # sent while the agent was busy
        c, kind = a.get("prompt"), (a.get("origin") or {}).get("kind")
    elif d.get("type") != "user" or d.get("isMeta") or d.get("isCompactSummary") or d.get("isSidechain"):
        return None
    blocks = [b for b in c if isinstance(b, dict)] if isinstance(c, list) else []
    results = [b for b in blocks if b.get("type") == "tool_result"]
    text = APP.sub("", words(c)).strip()
    if results:
        res, pd = d.get("toolUseResult"), d.get("permissionDecision") or {}
        if isinstance(res, dict) and res.get("answers"):
            return "answered a question: " + json.dumps(res["answers"], ensure_ascii=False)[:200], False
        if str(pd.get("source")).startswith("user") and pd.get("decision") != "accept" or any(
                b.get("is_error") and NO.search(json.dumps(b.get("content"))[:2000]) for b in results):
            return "refused a call" + (f": {text}" if text else ""), False
        return (text, False) if text and kind not in OTHERS else None
    if kind == "human":
        return text or "(no text)", bool(text)
    if not text and any(b.get("type") != "text" for b in blocks):
        text = "(a picture or a file)"
    return (text, False) if text and kind not in OTHERS else None


class Watch:
    """The transcripts of some sessions from a time on. read() takes only what is new since the last read()."""

    def __init__(self, since):
        self.since, self.at, self.said, self.shows, self.queue, self.blind, self.begun = since, {}, [], [], {}, [], set()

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
        first = d.get("type") == "user" and path not in self.begun
        if first:
            self.begun.add(path)
        if d.get("type") == "queue-operation":   # a message that waits has no record of its own yet; the oldest leaves first
            q, op, new = self.queue.setdefault(path, [0, 0]), d.get("operation"), int(last >= self.since)
            if op == "enqueue":
                q[new] += 1
            elif op == "popAll":
                q[:] = 0, 0
            elif any(q):
                q[0 if q[0] else 1] -= 1
        elif last < self.since or first and not d.get("origin") and BRIEF.match(words((d.get("message") or {}).get("content"))):
            return last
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
        return any(new for _, new in self.queue.values())

    def answer(self, pr, seen):
        """'ship', the reason to hold, or None for silence. The last word counts; `ship N` only after the notice was seen.
        self.no: the reason when it is a no to this version, not only an early `ship N` or a transcript that cannot be read."""
        self.no = None
        yes = [(at, bool(sure and re.fullmatch(rf"(?i)ship\s+#?{pr}[.!]?", text)), text) for at, text, sure in self.said]
        if yes:
            at, ship, text = max(yes, key=lambda x: (x[0], not x[1]))   # at the same time: the no
            if ship and seen and at >= seen:
                return "ship"
            if ship:
                return f"the owner wrote: {text} (before the notice was shown)"
            self.no = f"the owner wrote: {text[:200]}"
            return self.no
        return f"cannot read the transcript of session {self.blind[0]}" if self.blind else None
