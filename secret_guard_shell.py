"""secret_guard_shell: cut a Bash command into simple commands for agent-secret-guard (decision 45). Imported by it."""
import re
import shlex

SEGMENT = re.compile(r"\$\(|`|[()]|;|&&|\|\||\||&|\n")
TICK = re.compile(r"(?:\\.|[^\\`])*`", re.S)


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
    """(c with each `$(...)` and backtick cut out, quotes respected, [their bodies]); None on doubt. In its place a
    marker: \\1 inside double quotes (a space: the word stays), else \\0 (segments() drops a word it leaves empty)."""
    out, bodies, q, i = [], [], False, 0
    while i < len(c):
        k, n = c[i], 1
        if k == "\\":
            n = 2
        elif c.startswith("$(", i) or k == "`":
            j = end(c, i)
            if j is None:
                return None
            bodies.append(c[i + 1 + (k == "$"):j])
            out.append("\1" if q else "\0")
            i = j + 1
            continue
        elif k == '"':
            q = not q
        elif k == "'" and not q:
            n = c.find("'", i + 1) + 1 - i
            if n < 1:
                return None
        elif k == "#" and not q and (not i or c[i - 1] in " \t\n;&|("):  # kept as words, as before; no quotes in it
            n = (c.find("\n", i) + 1 or len(c) + 1) - 1 - i
        out.append(c[i:i + n])
        i += n
    return None if q or "\0" in c or "\1" in c else ("".join(out), bodies)


def segments(cmd, n=0):
    """Word lists, one per simple command; new lines start a new one. A `$(...)` or backtick body is a command of its
    own, judged before the one it sits in, which keeps its words across it (`grep -e $(x) -r .`). Never raises."""
    try:
        r = n < 4 and subs(cmd)  # deeper: the doubt path, which is faster on a long command
    except Exception:  # nested past Python's stack
        r = None
    if not r:  # doubt: cut at every `$(` and `)` as before, and judge the words joined across them too
        return simple(cmd.replace("$(", " ( ").replace("`", " ( ")) + simple(re.sub(r"\$\(|[`()]", " ", cmd))
    out, bodies = [], iter(r[1])
    for ws in simple(r[0]):
        for _ in re.findall("[\0\1]", "".join(ws)):  # each marker in order: a body runs before its command
            out += segments(next(bodies, ""), n + 1)
        out.append([w.replace("\0", "").replace("\1", " ") for w in ws if w.strip("\0") or not w])
    return out + [s for b in bodies for s in segments(b, n + 1)]  # none left unless simple() lost a marker


def simple(s):
    """Word lists, one per simple command, quotes respected; `(`, `)` and new lines start a new one."""
    s = s.replace("\n", " ; ")
    try:
        lx = shlex.shlex(s, posix=True, punctuation_chars=";&|()<>")
        lx.whitespace_split = True
        lx.commenters = ""  # a `#` would hide the rest: new lines are `;` here, so a comment ran to the end
        toks = list(lx)
    except ValueError:  # unbalanced quotes: split on the operators, quotes ignored
        return [seg.replace("'", "").replace('"', "").split() for seg in SEGMENT.split(s)]
    segs, cur, wr = [], [], False
    for t in toks:
        if wr:  # the word after `>` is a write target, not a read; its substitutions keep their place
            wr = False
            m = re.sub("[^\0\1]", "", t)
            if m:
                cur.append("\0" * len(m))
            continue
        if t and set(t) <= set(";&|()<>"):
            if any(c in ";|()" for c in t) or t in ("&", "&&"):
                segs.append(cur)
                cur = []
            wr = ">" in t and "(" not in t
            continue  # a `<` redirection: the next word is still a path
        cur.append(t)
    return segs + [cur]
