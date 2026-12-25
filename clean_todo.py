"""Open TODO rows of a session, for clean.py. Installed next to agent-clean. A delete cannot be undone, so
a TODO section this cannot read counts as open: only a section that is clearly empty lets the session go."""
import json, os, re

# shortcut: a translated heading ("Offen", "Tugas") is not seen, add its words here when owners use another language
HEAD = re.compile(r"(?P<hash>#{1,6}\s*)?(?:\d+\s*[.):\u00b7]?\s*)?(?P<bold>[*_]{1,3})?\s*(?:\d+\s*[.):\u00b7]?\s*)?(?:(?:your|open)\s+)?"
                  r"to[- ]?dos?(?!\.?[a-z0-9]|_+[a-z0-9])"
                  r"(?:\s+(?:table|list)\b)?\s*[*_]{0,3}\s*(?P<colon>:?)\s*[*_]{0,3}\s*(?P<rest>.*)", re.I)
MID = re.compile(r"\*\*TODO\*\*", re.I)   # a heading glued to the end of a sentence counts when a table follows
NONE = re.compile(r"[\W_]*(?:none|nothing|n/a)[\W_]*|[\s*_>]*[-\u2013\u2014][\s*_.]*", re.I)
SEP = re.compile(r"(?=.*\|)[\s|:-]*-[\s|:-]*")
ITEM = re.compile(r"(?:[-*+]|\d+[.)])\s+\S")
RULE = re.compile(r"([-*_])(?:\s*\1){2,}")
MAX_LINES, MAX_CHARS = 12, 240


def heading(lines, i, fenced):
    """Match when line i is a TODO heading, else None."""
    m = HEAD.fullmatch(lines[i])
    if m and not m["rest"].startswith("|"):   # "Todo | Action" is a table header
        if not m["rest"] or (not fenced and (m["hash"] or m["bold"] or m["colon"])):
            return m
    after = next((x for x in lines[i + 1:] if x), "")
    return HEAD.fullmatch("**TODO**") if not lines[i].startswith("|") and after.startswith("|") and MID.search(lines[i]) else None


def ends(line, level):
    """Does this line start the next section? A bold title ends only a TODO that is not a # heading."""
    if "|" in line:   # "# | Todo" is a table header
        return False
    m = re.match(r"(#{1,6})\s", line)
    return len(m[1]) <= level if m else level == 6 and bool(re.fullmatch(r"\*\*[^*]+\*\*:?", line))


def table_rows(body):
    """(data rows of every table, is the first thing in body a table)."""
    rows, first, i = [], False, 0
    start = next((n for n, x in enumerate(body) if x), -1)
    while i + 1 < len(body):
        if "|" in body[i] and SEP.fullmatch(body[i + 1]):
            first, i = first or i == start, i + 2
            while i < len(body) and body[i]:
                rows += [] if all(not c.strip(" -:") or NONE.fullmatch(c) for c in body[i].split("|")) else [body[i]]
                i += 1
        else:
            i += 1
    return rows, first


def section_rows(lines, i, m):
    """Open rows under the heading at line i; [] only when the section is clearly empty."""
    level = len((m["hash"] or "").strip()) or 6
    end = next((n for n in range(i + 1, len(lines)) if ends(lines[n], level)), len(lines))
    body = lines[i + 1:end]
    text = [x for x in body if x and not RULE.fullmatch(x)]
    said = [m["rest"]] if m["rest"] and (m["colon"] or not text) else []   # "TODO: rotate the key" is content, "TODO (for you)" is not
    if said + text and all(NONE.fullmatch(x) for x in said + text):
        return []
    rows, first = table_rows(body)
    items = [x for x in text if ITEM.match(x) and not NONE.fullmatch(x) and x not in rows]
    if first and not rows and not items and all(NONE.fullmatch(x) for x in said):
        return []
    if rows:
        return [x for x in said if not NONE.fullmatch(x)] + rows + items
    raw = [x for x in (lines[i:end] if text else lines[i:]) if x]   # nothing before the next title: show what follows
    cut = [x[:MAX_CHARS] + "..." if len(x) > MAX_CHARS else x for x in raw[:MAX_LINES]]
    return cut + ([f"... {len(raw) - MAX_LINES} more line(s) in the transcript"] if len(raw) > MAX_LINES else [])


def last_section(text):
    """Open rows of the last TODO section in one message, or None when it has none."""
    lines, found, fenced = [x.lstrip("> \t").rstrip() for x in text.split("\n")], None, False
    for i, x in enumerate(lines):
        if x.startswith(("```", "~~~")):
            fenced = not fenced
        elif m := heading(lines, i, fenced):
            found = section_rows(lines, i, m)
    return found


def said_text(d):
    """Text of an assistant record, one block per line: a heading that opens a block stays at a line start."""
    msg = d.get("message") if isinstance(d, dict) and d.get("type") == "assistant" else None
    c = msg.get("content") if isinstance(msg, dict) else None
    if isinstance(c, list):
        c = "\n".join(b["text"] for b in c if isinstance(b, dict) and isinstance(b.get("text"), str))
    return c if isinstance(c, str) else ""


def open_rows(files):
    """Open rows of the last TODO section the assistant wrote in each transcript. Raises OSError when one cannot be read."""
    rows = []
    for f in files:
        last, broken = [], []
        with open(f, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                try:
                    found = last_section(said_text(json.loads(line)))
                except ValueError:
                    if re.search(r"\bto[- ]?dos?\b", line.replace("\\n", " "), re.I):
                        broken = ["a broken transcript line mentions TODO: read it in " + f]
                    continue
                last = last if found is None else found
        rows += last + broken
    return rows


def unsaved(todo, sid, saved):
    """Why the session stays, or ''. saved: text of the --open-saved file, None without the flag."""
    if not todo:
        return ""
    if saved is None:
        return f"{len(todo)} open TODO row(s): write them and the session id to a lasting file, then add --open-saved FILE"
    if re.search(rf"(?<![\w-])(?:{re.escape(sid)}|{re.escape(sid[:8])})(?![\w-])", saved):
        return ""
    return f"{len(todo)} open TODO row(s): the --open-saved file does not name this session, write its id ({sid[:8]}) next to its rows"


def read_saved(path, doomed):
    """(text, '') of the --open-saved file, or ('', why it is refused). doomed: paths this run may delete."""
    real = os.path.realpath(path)
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        text = ""
    if not text.strip():
        return "", "missing or empty, write the open rows there first"
    if any(real == d or real.startswith(d + os.sep) for d in map(os.path.realpath, doomed)):
        return "", "it is inside a session that would be deleted, write the open rows to a lasting file"
    return text, ""
