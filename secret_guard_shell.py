"""secret_guard_shell: cut a Bash command into simple commands for agent-secret-guard (decision 45). Imported by it."""
import re
import shlex
import signal


class Late(BaseException):
    """The check ran past its budget. Not an Exception: no `except Exception` on the way may swallow it as doubt."""


def within(s, f, *a):
    """f(*a), or Late after s seconds (SIGALRM: main thread only)."""
    def late(*_):
        raise Late

    signal.signal(signal.SIGALRM, late)
    signal.alarm(s)
    try:
        return f(*a)
    finally:
        signal.alarm(0)


BRACE = re.compile(r"\{([^{}]*,[^{}]*)\}")


def braces(word):
    """`a{b,c}d` -> [abd, acd]; nested groups too, at most 64 results."""
    if word.count("{") > 64:  # each group is one recursion level: 1000 hit Python's limit. Judged as written
        return [word]
    m = BRACE.search(word)
    if not m:
        return [word]
    out = []
    for alt in m.group(1).split(","):
        out += braces(word[:m.start()] + alt + word[m.end():])
        if len(out) >= 64:  # stop here: walking all 2^k alternatives first passes the hook timeout
            break
    return out[:64]

SEGMENT = re.compile(r"\$\(|`|[()]|;|&&|\|\||\||&|\n")
TICK = re.compile(r"(?:\\.|[^\\`])*`", re.S)
OPEN, CLOSE = ["\0("], ["\0)"]  # around a substitution body's segments: check() keeps its cd and find roots inside
RESET = ["\0!"]  # check() starts again from the first folder
LITERAL = ["\0="]  # a RESET before the loose() reading, the last one: check() judges its words with no glob
FD = re.compile(r"""('[^']*'|"(?:\\.|[^"\\])*")|(?<![^\s;&|()])(?:\d+|\{\w+\})(?=[<>])""")  # quoted text, or the N of `N>`
NO_FILE = re.compile(r"\d+$|-?$|/dev/(?!null$|shm/)|/proc/|[<>(]")  # a `>` target that is no file: fd, terminal, `>(cmd)`
ANSI = re.compile(r"\$'((?:\\.|[^\\'])*)'", re.S)
ESC = re.compile(r"\\(x[0-9A-Fa-f]{1,2}|u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|c.|[0-7]{1,3}|.)", re.S)
NUM = re.compile(r"\\(x[0-9A-Fa-f]{1,2}|u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|c.|[0-7]{1,3})", re.S)  # can spell a name
DEFAULT = re.compile(r"\$\{\w+:?[-=+?]([^{}]*)\}")  # `${x:-word}` and its kin
CTRL = dict(zip("abeEfnrtv", "\a\b\x1b\x1b\f\n\r\t\v"))


def unescape(m):
    """One `$'...'` escape as bash 5.2 decodes it; a `\\x`, `\\u`, `\\U` with no hex digit stays as written."""
    e = m.group(1)
    if e[0] in "xuU" and len(e) > 1:
        n = int(e[1:], 16)
        return chr(n) if n < 0x110000 and not 0xD800 <= n < 0xE000 else m.group(0)  # no code point: as written
    if e[0] == "c" and len(e) > 1:
        return chr(127 if e[1] == "?" else ord(e[1]) & 31)
    return chr(int(e, 8) & 255) if e[0] in "01234567" else CTRL.get(e, e if e in "\\'\"?" else "\\" + e)


def plain(m):
    return "'" + ESC.sub(unescape, m.group(1)).split("\0")[0].replace("'", "'\\''") + "'"  # bash ends it at a NUL


def loose(c):
    """c read with no context, for when ansi() misreads it (a `'` in a comment or here-doc, a `case` `)`): every
    escape that can spell a name decoded, `${x:-w}` as w, quotes dropped, a NUL a word end. Judged on top: may deny
    more, never less. Every `$'`: bash decodes one mid-word too (`~/$'\\x2essh'`); a regex `)$'` read so names no
    protected file."""
    return DEFAULT.sub(r" \1 ", NUM.sub(unescape, c.replace("$'", "'"))).translate({0: " ", 34: None, 39: None})


def ansi(c):
    """c with each `$'...'` (ANSI-C quoting) written as a plain '...' word, its escapes decoded; None on doubt. Skips
    quoted text; inside double quotes only a `$(` body is plain shell again."""
    out, st, i = [], [""], 0  # st: open contexts, "" plain, '"' double quotes, "(" a paren
    while i < len(c):
        k, n, w = c[i], 1, None
        if k == "\\":
            n = 2
        elif c.startswith("$(", i):
            n = 2
            st.append("(")
        elif st[-1] == '"':
            if k == '"':
                st.pop()
        elif k in "\"(":
            st.append(k)
        elif k == ")":
            if len(st) > 1:
                st.pop()
        elif k == "'":
            n = c.find("'", i + 1) + 1 - i
            if n < 1:
                return None
        elif c.startswith("$'", i):
            m = ANSI.match(c, i)
            if not m:
                return None
            w, n = plain(m), m.end() - i
        out.append(c[i:i + n] if w is None else w)
        i += n
    return "".join(out)


def cuts(cmd, a=True):
    """segments(), then today's cut at every `$(` and `)` from the start again (RESET): the new cut never judges a
    command more loosely than the old one, whose `cd` tracking it would otherwise lean on (`cd x | echo $(cd ~)`).
    Not covered: a command the old cut denied only because a `"` inside a double-quoted substitution broke its quote
    pairing; each such leak found needs a hiding form the old cut lets through on its own too. `$'...'` is one only
    where both readers miss it: it is decoded in context by ansi() and once context-free by loose(), each judged too.
    An error in either is doubt: the raw text is judged anyway."""
    cmd = cmd.replace("\0", "")  # bash drops a NUL byte; left in, it could spell a marker (`"\0!"` is RESET)
    if a and "$'" in cmd:  # judged as before first, then as bash reads `$'...'`: never looser
        vs = {}  # reading -> its marker; the same text as the ansi() reading keeps RESET, judged with globs
        # ANSI.sub: on doubt every match
        for f, m in ((lambda: ansi(cmd) or ANSI.sub(plain, cmd), RESET), (lambda: loose(cmd), LITERAL)):
            try:
                vs.setdefault(f(), m)
            except Exception:  # doubt: the raw text below is judged in any case; an escape must not fail open
                pass
        return cuts(cmd, False) + [s for v, m in vs.items() if v and v != cmd for s in [m] + cuts(v, False)]
    try:
        r = subs(cmd)
    except Exception:  # nested past Python's stack
        r = None
    old = r[2] if r else cmd
    return segments(cmd, 0, r) + [RESET] + simple(old.replace("$(", " ( ").replace("`", " ( "))


def end(c, i):
    """Index of the `)` or backtick that ends the substitution opened at c[i]; None on doubt (no end)."""
    if c[i] == "`":
        m = TICK.match(c, i + 1)
        return m and m.end() - 1
    d, q, i = 1, False, i + 2
    while i < len(c):
        k = c[i]
        if k == "\\":
            i += 1
        elif c.startswith("$(", i) or k == "`":
            i = end(c, i)
            if i is None:
                return None
        elif k == '"':
            q = not q
        elif q:
            pass
        elif k == "'":
            i = c.find("'", i + 1)
            if i < 0:
                return None
        elif k == "#" and c[i - 1] in " \t\n;&|(":  # a comment, which can hide a `)`, runs to the line end
            i = c.find("\n", i)
            if i < 0:
                return None
        elif k in "()":
            d += 1 if k == "(" else -1
            if not d:
                return i
        i += 1
    return None


def subs(c):
    """(c with each `$(...)` and backtick cut out, quotes respected, [their bodies], today's text); None on doubt. In
    its place a marker: \\1 inside double quotes (the word stays), else \\0 (segments() drops a word it leaves empty).
    Today's text is c with the `"` inside a double-quoted substitution blanked, so its quote pairing holds."""
    out, old, bodies, q, i = [], [], [], False, 0
    while i < len(c):
        k, n, m, o = c[i], 1, None, None
        if k == "\\":
            n = 2
        elif c.startswith("$(", i) or k == "`":
            j = end(c, i)
            if j is None:
                return None
            bodies.append(c[i + 1 + (k == "$"):j])
            n, m = j + 1 - i, "\1" if q else "\0"
            o = c[i:j + 1].replace('"', " ") if q else None
        elif k == '"':
            q = not q
            if c.startswith('""', i) and q:  # an empty word: \2 keeps it when a substitution follows (`""$(x)`)
                n, m, q = 2, "\2", False
        elif k == "'" and not q:
            n = c.find("'", i + 1) + 1 - i
            if n < 1:
                return None
            m = "\2" if n == 2 else None
        elif k == "#" and not q and (not i or c[i - 1] in " \t\n;&|("):  # kept as words, as before; no quotes in it
            n = (c.find("\n", i) + 1 or len(c) + 1) - 1 - i
        out.append(c[i:i + n] if m is None else m)
        old.append(c[i:i + n] if o is None else o)
        i += n
    return None if q or re.search("[\0-\2]", c) else ("".join(out), bodies, "".join(old))


def segments(cmd, n=0, r=()):
    """Word lists, one per simple command; new lines start a new one. A `$(...)` or backtick body is a command of its
    own, judged before the one it sits in, which keeps its words across it (`grep -e $(x) -r .`). Never raises. `r`:
    subs(cmd) when the caller has it."""
    try:
        r = (n < 4 and subs(cmd)) if r == () else r  # deeper: the doubt path, which is faster on a long command
    except Exception:  # nested past Python's stack
        r = None
    if not r:  # doubt: cut at every `$(` and `)` as before, and judge the words joined across them too
        return simple(cmd.replace("$(", " ( ").replace("`", " ( ")) + simple(re.sub(r"\$\(|[`()]", " ", cmd))
    out, bodies = [], iter(r[1])
    for ws in simple(r[0]):
        for _ in re.findall("[\0\1]", "".join(ws)):  # each marker in order: a body runs before its command
            out += [OPEN] + segments(next(bodies, ""), n + 1) + [CLOSE]
        out.append([re.sub("[\0-\2]", "", w) for w in ws if w.strip("\0") or not w])
    return out + [s for b in bodies for s in [OPEN] + segments(b, n + 1) + [CLOSE]]  # none unless simple() lost one


def simple(s):
    """Word lists, one per simple command, quotes respected; `(`, `)` and new lines start a new one."""
    # `2>x`: the 2 is no word; \3 in its place says that stdout stays where it was. A \3 in the command itself is text
    s = FD.sub(lambda m: m.group(1) or ("" if m.group() == "1" else "\3"), s.replace("\3", "_").replace("\n", " ; "))
    try:
        lx = shlex.shlex(s, posix=True, punctuation_chars=";&|()<>")
        lx.whitespace_split = True
        lx.commenters = ""  # a `#` would hide the rest: new lines are `;` here, so a comment ran to the end
        toks = list(lx)
    except ValueError:  # unbalanced quotes: split on the operators, quotes ignored
        return [seg.replace("'", "").replace('"', "").replace("\3", "").split() for seg in SEGMENT.split(s)]
    segs, cur, wr, rd, reads, other = [], [], False, False, [], False
    for t in toks:
        if t == "\3":
            other = True
            continue
        if wr:  # the word after `>` is a write target, not a read; its substitutions keep their place
            if not other:  # the last redirect of stdout counts: `> f 1>&2` prints
                reads = [r for r in reads if r != [">"]]
                if not NO_FILE.match(t):
                    reads.append([">"])  # stdout goes to a file: to_file() in secret_guard_settings.py
            wr = other = False
            m = re.sub("[^\0\1]", "", t)
            if m:
                cur.append("\0" * len(m))
            continue
        if rd:  # the word after `<` is read but is no argument (`grep -r x </dev/null` searches the folder)
            rd = False
            reads.append(["<", t])
            continue
        if t and set(t) <= set(";&|()<>"):
            if any(c in ";|()" for c in t) or t in ("&", "&&"):
                segs += [cur] + reads
                cur, reads = [], []
            wr = ">" in t and "<" not in t and "(" not in t  # `<>` opens for reading too
            rd = "<" in t and not wr and "(" not in t  # judged as a path, in a segment of its own after the command
            continue
        cur.append(t)
    return segs + [cur] + reads
