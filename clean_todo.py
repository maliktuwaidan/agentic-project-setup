"""Open TODO rows of a session, for clean.py. Installed next to agent-clean. A delete cannot be undone, so
a TODO section this cannot read counts as open: only a section that is clearly empty lets the session go."""
import json, os, re

# shortcut: a translated heading ("Offen", "Tugas") is not seen, add its words here when owners use another language
NUM = r"(?:\d{1,3}\s{0,3}[.):\u00b7]?\s{0,3})?"
WORD = r"to[- ]?dos?(?!\.?[a-z0-9]|_+[a-z0-9])"
HEAD = re.compile(r"(?P<hash>#{1,6}\s{0,3})?" + NUM + r"(?P<bold>[*_]{1,3})?\s{0,3}" + NUM + r"(?:(?:your|open)\s{1,3})?" + WORD +
                  r"(?:\s+(?:table|list)\b)?\s*[*_]{0,3}\s*(?P<colon>:?)\s*[*_]{0,3}\s*(?P<rest>.*)", re.I)
MID = re.compile(r"\*\*TODO\*\*", re.I)   # a heading glued to the end of a sentence counts when a table follows
SAID = re.compile(r"(?<![\w./`-])" + WORD + r"(?P<rest>.*)", re.I)   # the word anywhere in a line
TABLE = re.compile(r"\|?\s*#\s*\|\s*" + WORD + r"\s*\|.*", re.I)   # the header of a todo table
LEAD = re.compile(r"#{1,6}\s|(?:[-*+]\s+|\d{1,3}[.)]\s+)?(?:[^\w\s|`*<]{1,4}\s*)?(?:\*\*|__|<(?:b|strong|h\d)>)|[-*+]\s+" + WORD + r"\s*:", re.I)
NONE = re.compile(r"[\W_]*(?:none|nothing|n/a)[\W_]*|[\s*_>]*[-\u2013\u2014][\s*_.]*", re.I)
FOOT = re.compile(r"[*_]{0,3}(?:skipped/risk|skipped|lesson|state|skills)\s?:.*", re.I)   # closing lines of the reply contract
SEP = re.compile(r"(?=.*\|)[\s|:-]*-[\s|:-]*")
ITEM = re.compile(r"(?:[-*+]|\d+[.)])\s+\S")
RULE = re.compile(r"([-*_])(?:\s*\1){2,}")
FENCE = re.compile(r"(`{3,}|~{3,})(.*)")
MAX_LINES, MAX_CHARS = 12, 240


def heading(lines, i, fenced):
    """Match when line i is a TODO heading, else None."""
    m = HEAD.fullmatch(lines[i])
    if m and not m["rest"].startswith("|"):   # "Todo | Action" is a table header
        if not m["rest"] or (not fenced and (m["hash"] or m["bold"] or m["colon"])):
            return m
    after = next((x for x in lines[i + 1:] if x), "")
    return HEAD.fullmatch("**TODO**") if not lines[i].startswith("|") and after.startswith("|") and MID.search(lines[i]) else None


def mention(lines, i):
    """A line that may be a TODO heading in another form: "## Remaining TODO", "- **TODO:** x", "TODO (for you)" over a list."""
    m = None if lines[i].startswith("|") else SAID.search(lines[i])
    leads = lines[i].rstrip("*_ ").endswith(":")
    if not m or (not leads and re.search(r"\bno $", lines[i][:m.start()], re.I)):   # "no TODO left"
        return None
    after = next((x for x in lines[i + 1:] if x), "")
    alone = leads or re.fullmatch(r"\W{0,9}(?:\([^)]{0,200}\))?\W{0,9}|</\w+>", m["rest"])
    if not (LEAD.match(lines[i]) or after.startswith("|") or (alone and ITEM.match(after))):
        return None
    hashes = re.match(r"#{1,6}\s", lines[i])
    return {"hash": hashes[0] if hashes else "", "colon": "", "rest": "" if alone else m["rest"]}


def ends(line, level):
    """Does this line start the next section? A bold title ends only a TODO that is not a # heading, so what stands
    under a bold sub-title of an empty bold TODO is not seen."""
    if "|" in line:   # "# | Todo" is a table header
        return False
    m = re.match(r"(#{1,6})\s", line)
    return len(m[1]) <= level if m else level == 6 and bool(re.fullmatch(r"\*\*[^*]+\*\*:?", line))


def table_rows(body):
    """(data rows of every table, the lines outside a table). A numbered line in the place of the header is a row."""
    rows, rest, i = [], [], 0
    while i < len(body):
        if "|" in body[i] and i + 1 < len(body) and SEP.fullmatch(body[i + 1]):
            rows += [body[i]] if re.match(r"\|?\s*\d+\s*\|", body[i]) else []
            i += 2
            while i < len(body) and body[i]:
                rows += [] if all(not c.strip(" -:") or NONE.fullmatch(c) for c in body[i].split("|")) else [body[i]]
                i += 1
        else:
            rest += [body[i]] if body[i] else []
            i += 1
    return rows, rest


def section_rows(lines, i, m):
    """Open rows under the heading at line i; [] only when the section is clearly empty."""
    level = len((m["hash"] or "").strip()) or 6
    end = next((n for n in range(i + 1, len(lines)) if ends(lines[n], level)), len(lines))
    table = next((n for n in range(i + 1, end) if lines[n].startswith("|")), end)
    body = [x for n, x in enumerate(lines[i + 1:end], i + 1) if not RULE.fullmatch(x) and not (n > table and FOOT.fullmatch(x))]
    rows, text = table_rows(body)
    some = any(body)
    said = [m["rest"]] if m["rest"] and (m["colon"] or not some) else []   # "TODO: rotate the key" is content, "TODO (for you)" is not
    left = [x for x in said + text if not NONE.fullmatch(x)]
    if rows:
        return [x for x in left if x in said] + rows + [x for x in left if x in text and ITEM.match(x)]
    if (said or some) and not left:
        return []
    raw = [x for x in (lines[i:end] if said or some else lines[i:]) if x]   # nothing before the next title: show what follows
    cut = [x[:MAX_CHARS] + "..." if len(x) > MAX_CHARS else x for x in raw[:MAX_LINES]]
    return cut + ([f"... {len(raw) - MAX_LINES} more line(s) in the transcript"] if len(raw) > MAX_LINES else [])


def last_section(text):
    """(open rows of every TODO section in one message, None when it has none; rows under lines that may be a heading)."""
    lines, found, maybe, fence = [x.lstrip("> \t").rstrip() for x in text.split("\n")], None, [], ""
    for i, x in enumerate(lines):
        f = FENCE.match(x)
        if f and not fence and not (x[0] == "`" and "`" in f[2]):   # ```git push``` on one line opens nothing
            fence = f[1]
        elif f and fence and f[1].startswith(fence) and not f[2].strip():
            fence = ""
        elif m := heading(lines, i, bool(fence)):
            found = (found or []) + section_rows(lines, i, m)
        elif TABLE.fullmatch(x) and SEP.fullmatch("".join(lines[i + 1:i + 2])):   # no heading; under one, open_rows drops the copy
            found = (found or []) + section_rows(lines, i - 1, HEAD.fullmatch("**TODO**"))
        elif not fence and (m := mention(lines, i)):
            maybe += section_rows(lines, i, m)
    return found, maybe


def said_text(d):
    """Text of an assistant record, one block per line: a heading that opens a block stays at a line start."""
    msg = d.get("message") if isinstance(d, dict) and d.get("type") == "assistant" else None
    c = msg.get("content") if isinstance(msg, dict) else None
    if isinstance(c, list):
        c = "\n".join(b["text"] for b in c if isinstance(b, dict) and isinstance(b.get("text"), str))
    return c if isinstance(c, str) else ""


def open_rows(files):
    """Open rows of the last TODO section the assistant wrote in each transcript, plus those under any later line that may
    be a TODO heading. Raises OSError when a transcript cannot be read."""
    rows = []
    for f in files:
        last, broken = [], []
        with open(f, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                try:
                    found, maybe = last_section(said_text(json.loads(line)))
                except ValueError:
                    if re.search(r"\bto[- ]?dos?\b", line.replace("\\n", " "), re.I):
                        broken = ["a broken transcript line mentions TODO: read it in " + f]
                    continue
                last = (last if found is None else found) + maybe
        rows += list(dict.fromkeys(last)) + broken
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
