"""Imported by wait-guard.py: finds commands that match a process by text. It reads the shell words of a command line and follows
$(...), sh -c '...', eval and trap; an argument, quoted text and a command for ssh or docker are no commands of this shell.
Known limits: a heredoc fed to a shell, ps | grep | kill, and a kill loop fed by < <(pgrep -f x) pass."""
import re

TEXT = ("Do not match a process by text: `pgrep -f` in a wait loop finds the loop's own shell and never ends; `pkill -f`, `killall` and a kill "
        "of what `pgrep -f` found can end a process of another session. Note the PID at the start (`cmd & pid=$!`), then `kill \"$pid\"`; "
        "wait with `tail --pid=$pid -f /dev/null`, `kill -0 \"$pid\"` or on a marker file. AGENT_WAIT_GUARD=0 turns this off.")
# the parts of a command line, outside and inside double quotes
LEX = re.compile(r"\\.|\$'(?:\\.|[^'\\])*'|'[^']*'|[$<>]?\(|&>>?|[<>]+[&|]?|\|[|&]?|&&|[ \t\r]+|(?<![^\s;&|()])#[^\n]*|[^\\'\"`$<>()|&;\s#]+|.", re.S)
INQ = re.compile(r"\\[$`\"\\\n]|\$\(|[^\\\"`$]+|.", re.S)
LEADS = set("until while if elif then else do ! { }".split())
WRAP = {"sudo": "ughpCUD", "doas": "u", "timeout": "ks", "env": "uCS", "nice": "n", "ionice": "cnp", "stdbuf": "ioe", "xargs": "IndPLsaE",   # options with a value
        "exec": "a", "time": "fo", **dict.fromkeys("rtk bypass proxy nohup setsid command builtin".split(), "")}
FULL = re.compile(r"--fu?l*\Z|-[^-dFgGPrstuU]*[f$\0\1]")   # -f, -af, --full, -$X
OWN = re.compile(r"^-(?:(?:[a-z]*[Pgs]|-(?:parent|pgroup|session)[=\n])\n?(?!1$)[\d$][\w${}!,]*|(?:[a-z]*F|-pidfile[=\n])\n?[^\n\0\1-][^\n\0\1]*)$", re.M)


def unwrap(words):
    """The name and arguments of what a command really runs: without VAR=x, loop words, sudo, timeout N, xargs, ..."""
    i = 0
    while i < len(words) and "=(" not in words[i]:   # an array is no command
        w = words[i].split("/")[-1]
        i += 1
        if w in LEADS or re.match(r"\w+\+?=", words[i - 1]):
            continue
        if w not in WRAP:
            return w, words[i:]
        while i < len(words) and words[i][:1] == "-":
            o = words[i]
            if w == "command" and o in ("-v", "-V"):
                return "", []
            i += 2 if len(o) < 4 and o[-1] in WRAP[w] or o in ("--user", "--group", "--signal", "--kill-after") else 1
        i += w == "timeout"
    return "", []


def procs(text):
    """What the commands of a text do, in order, also those in $(...), sh -c '...', eval and trap: "open" and "shut" (a loop), "sleep",
    "pgrep" (with -f), "kill" (by text). An argument, quoted text or a command for ssh is no command."""
    out, held = [], set()   # held: variables with the PIDs of a pgrep -f; in a word \0 stands for a $(...) that gives them, \1 for another

    def ran(words, fed, marks):
        """Notes one command; True when it hands on the PIDs of a pgrep -f."""
        name, args = unwrap(words)
        opts = args[:args.index("--")] if "--" in args else args
        got = fed or any("\0" in w for w in words)
        if got:
            held.update(m[1] for m in (re.match(r"(\w+)\+?=.*\0", w, re.S) for w in words) if m)
            held.update(args if name in ("for", "read") else ())
        if name in ("for", "select"):
            marks = []   # the loop starts after the $(...) in its list
            out.append(marks)
        marks += ["open"] * (name in ("for", "select") or any(w in ("until", "while") for w in words[:words.index(name) if name in words else 9]))
        if name in ("done", "sleep"):
            marks.append("shut" if name == "done" else name)
        elif name in ("pgrep", "pkill") and any(map(FULL.match, opts)):
            if name == "pgrep" or "-0" in opts:
                marks.append("pgrep")
                return True
            if not OWN.search("\n".join(opts)) or any(o[:5] == "--inv" for o in opts):
                marks.append("kill")
        elif name == "killall" and not {"-0", "-l", "--list", "-V", "--version", "--help"} & set(args):
            marks.append("kill")
        elif name == "kill" and "-0" not in args and (fed or any("\0" in a or held & set(re.findall(r"\$\{?(\w+)", a)) for a in args)):
            marks.append("kill")
        elif name in ("sh", "bash", "dash", "zsh", "su"):
            i = next((i for i, a in enumerate(args) if re.match(r"-\w*c\Z", a)), len(args))
            marks += procs("".join(args[i + 1:i + 2]))
        elif name in ("eval", "trap"):
            marks += procs(" ".join(args if name == "eval" else args[:1]))
        return got

    def read(pos, close):
        """Reads commands up to the closing sign; where that ends, and whether they give the PIDs of a pgrep -f."""
        words, word, marks, depth, skip, quoted, fed, gives = [], None, [], 0, False, False, False, False
        out.append(marks)
        while True:
            m = (INQ if quoted else LEX).match(text, pos)
            t = m[0] if m else ""   # "": the end, also of a quote that never closes
            pos += len(t)
            if t == '"':
                quoted, word = not quoted, word or ""
            elif t in ("$(", "<(", ">(") or t == "`" and (quoted or close != t):
                pos, hit = read(pos, t if t == "`" else ")")
                word = (word or "") + "\1\0"[hit]
            elif t == "(" and word and word[-1] == "=":
                word, depth = word + t, depth + 1
            elif t and (quoted or t[0] not in " \t\r\n;&|<>()`" and (t[0] != "#" or word is not None)):
                if len(t) > 1 and t[0] == "\\":
                    t = t[1:].strip("\n")
                elif len(t) > 1 and not quoted and t[-1] == "'":
                    t = t[t.index("'") + 1:-1]
                word = (word or "") + t
            else:
                if word is not None and not (t[:1] in ("<", ">") and word.isdigit()):   # not the 2 of 2>
                    words += [] if skip else [word]
                    skip = False
                word = None
                if t[:1] in (" ", "\t", "\r", "#"):
                    continue
                if "<" in t or ">" in t:
                    skip = True   # the file name is no word of the command
                    continue
                hit = ran(words, fed, marks) if words else fed
                gives, fed = gives or hit, hit and (t in ("|", "|&") or not words)
                if not t or t == close and not depth:
                    return pos, gives
                depth = max(0, depth + (t == "(") - (t == ")"))
                words, marks, skip = [], [], False
                out.append(marks)

    read(0, "")
    return [m for marks in out for m in marks]


def bytext(cmd):
    """True for a kill by text, or a loop with a sleep and a pgrep -f; cmd is without its heredocs."""
    depth, seen = 0, set()
    try:
        for m in procs(cmd) if re.search("pgrep|pkill|killall", cmd) else ():
            depth = max(0, depth + (m == "open") - (m == "shut"))
            seen = seen | {m} if depth else set()
            if m == "kill" or {"pgrep", "sleep"} <= seen:
                return True
    except RecursionError:   # hundreds of nested $(: nobody can say what runs
        return True
    return False
