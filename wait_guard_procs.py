"""Imported by wait-guard.py: finds commands that match a process by text. It reads the shell words of a command line and follows
$(...), sh -c '...', eval and trap; an argument, quoted text and a command for ssh or docker are no commands of this shell.
Known limits, these pass: a heredoc or a text fed to a shell, ps | grep | kill, a PID saved with printf -v, and a command that another one
starts (flock, watch, find -exec, parallel, coproc)."""
import re

TEXT = ("Do not match a process by text: `pgrep -f` in a wait loop finds the loop's own shell and never ends; `pkill -f`, `killall` and a kill "
        "of what `pgrep -f` found can end a process of another session. Note the PID at the start (`cmd & pid=$!`), then `kill \"$pid\"`; "
        "wait with `tail --pid=$pid -f /dev/null`, `kill -0 \"$pid\"` or on a marker file. AGENT_WAIT_GUARD=0 turns this off.")
# the parts of a command line, outside and inside double quotes
LEX = re.compile(r"\\.|\$'(?:\\.|[^'\\])*'|'[^']*'|[$<>]?\(|&>>?|[<>]+[&|]?|\|[|&]?|&&|;;&?|;&|[ \t\r]+|(?<![^\s;&|()])#[^\n]*|[^\\'\"`$<>()|&;\s#]+|.", re.S)
INQ = re.compile(r"\\[$`\"\\\n]|\$\(|[^\\\"`$]+|.", re.S)
LEADS = set("until while if elif then else do ! { }".split())
WRAP = {"sudo": "ughpCUD", "doas": "u", "timeout": "ks", "env": "uCS", "nice": "n", "ionice": "cnp", "stdbuf": "ioe", "xargs": "IndPLsaE",   # options with a value
        "exec": "a", "time": "fo", **dict.fromkeys("rtk bypass proxy nohup setsid command builtin function".split(), "")}
# in a word \0 stands for a $(...), \1 for one that only reads a file: $(cat app.pid)
FULL = re.compile(r"--fu?l*\Z|-[^-dFgGPrstuU]*[f$\0\1]")   # -f, -af, --full, -$X
OWN = re.compile(r"^-(?:(?:[a-z]*[Pgs]|-(?:parent|pgroup|session)[=\n])\n?(?!1$)[\d$\1][\w${}!,\1]*|(?:[a-z]*F|-pidfile[=\n])\n?[^\n\0\1-][^\n\0\1]*)$", re.M)
PID = re.compile(r"-*(?:\d*|%\d+|\$[!$]|[\1]|\$\{?([A-Za-z_]\w*)(?:[^\w$\0\1][^$\0\1]*)?)")   # 12, %1, $!, $$, $(cat f), $p, ${p[0]}; no other sign
DEEP = 20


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
        i += w in ("timeout", "function")
    return "", []


def procs(text, level=0):
    """What the commands of a text do, in order, also those in $(...), sh -c '...', eval and trap: "open" and "shut" (a loop), "sleep",
    "pgrep" (with -f), "kill" (by text), (name, value) for a variable, ("", PIDs) for a kill. An argument, quoted text or a command for
    ssh is no command."""
    if level > DEEP:   # eval eval eval ...: nobody can say what runs
        return ["kill"]
    out = []

    def ran(words, marks):
        """Notes one command; True for one that only reads a file."""
        name, args = unwrap(words)
        opts = args[:args.index("--")] if "--" in args else args
        for i, w in enumerate(words):
            m = re.match(r"(\w+)\+?=(.*)", w, re.S)
            if m:
                array = m[2][:1] == "("
                marks.append((m[1], " ".join([m[2]] + words[i + 1:] if array else [m[2]])))
                if array:
                    break
        if name in ("for", "select"):
            marks = []   # the loop starts after the $(...) in its list
            out.append(marks)
            marks += [(args[0], " ".join(args[2:]) or "\0")] if args else []
        marks += ["open"] * (name in ("for", "select") or any(w in ("until", "while") for w in words[:words.index(name) if name in words else 9]))
        if name in ("done", "sleep"):
            marks.append("shut" if name == "done" else name)
        elif name in ("read", "mapfile", "readarray"):
            marks += [(a, "\0") for a in args]
        elif name in ("pgrep", "pkill") and any(map(FULL.match, opts)):
            if not OWN.search("\n".join(opts)) or any(o[:5] == "--inv" for o in opts):
                marks.append("pgrep" if name == "pgrep" or "-0" in opts else "kill")
        elif name == "killall" and not {"-0", "-l", "--list", "-V", "--version", "--help"} & set(args):
            marks.append("kill")
        elif name == "kill" and not {"-0", "-l", "-L"} & set(args):
            first = 2 if args[:1] in (["-s"], ["-n"]) else "".join(args[:1])[:1] == "-"
            marks.append(("", " ".join(a for a in args[first:] if a != "--") or "\0"))   # none: from xargs
        elif name in ("sh", "bash", "dash", "zsh", "su"):
            i = next((i for i, a in enumerate(args) if re.match(r"-\w*c\w*\Z", a)), len(args))
            marks += procs(next((a for a in args[i + 1:] if a[:1] not in "-+"), ""), level + 1)
        elif name in ("eval", "trap"):
            args = args[args[:1] == ["--"]:]
            marks += procs(" ".join(args if name == "eval" else args[:1]), level + 1)
        return name == "cat" and args not in ([], ["-"]) and "\0" not in "".join(args)

    def read(pos, close):
        """Reads commands up to the closing sign; where that ends, and whether they only read a file."""
        words, word, marks, depth, skip, quoted, reads = [], None, [], 0, False, False, True
        array, cases, pat = False, 0, 0   # cases: open case commands; pat: above 0 in a pattern of one, -1 in [[ ]]: ( | ; start no command there
        out.append(marks)
        while True:
            m = (INQ if quoted else LEX).match(text, pos)
            t = m[0] if m else ""   # "": the end, also of a quote that never closes
            pos += len(t)
            if t == "\\\n":
                continue
            if t == '"':
                quoted, word = not quoted, word or ""
            elif t in ("$(", "<(", ">(") or t == "`" and (quoted or close != t):
                pos, hit = read(pos, t if t == "`" else ")")
                word = (word or "") + "\0\1"[hit]
            elif t == "(" and word and word[-1] == "=" and not pat:
                word, depth, array = word + t, depth + 1, True
            elif t and (quoted or t[0] not in " \t\r\n;&|<>()`" and (t[0] != "#" or word is not None)):
                if len(t) > 1 and t[0] == "\\":
                    t = t[1:]
                elif len(t) > 1 and not quoted and t[-1] == "'":
                    t = t[t.index("'") + 1:-1]
                word = (word or "") + t
            else:
                if word is not None and not (t[:1] in ("<", ">") and word.isdigit()):   # not the 2 of 2>
                    words += [] if skip else [word]
                    skip = False
                    if pat < 1 and word in ("[[", "]]"):
                        pat = -(word == "[[" and LEADS.issuperset(words[-2:-1]))
                    elif not pat and word == "in" and words[-3:-2] == ["case"] and LEADS.issuperset(words[-4:-3]):
                        words, cases, pat = [], cases + 1, 1
                    elif cases and words == ["esac"]:
                        words, cases, pat = [], cases - 1, 0
                word = None
                if t[:1] in (" ", "\t", "\r", "#") or t and pat < 0 or t == "\n" and array:
                    continue
                if t and pat:
                    pat += (t == "(" and words != []) - (t == ")")   # not the ( before a pattern
                    words = words if pat else []
                    continue
                if "<" in t or ">" in t:
                    skip = True   # the file name is no word of the command
                    continue
                if words and text[pos - 1:pos + 1] != "()":   # name(): a function gets its name
                    reads = ran(words, marks) and reads
                if not t or t == close and not depth:
                    return pos, reads
                depth = max(0, depth + (t == "(") - (t == ")"))
                pat = int(cases > 0 and t in (";;", ";&", ";;&"))
                words, marks, skip, array = [], [], False, False
                out.append(marks)

    read(0, "")
    return [m for marks in out for m in marks]


def bytext(cmd):
    """True for a kill by text, a loop with a sleep and a pgrep -f, or a pgrep -f and a kill of a PID that is not known to come from
    something else; cmd is without its heredocs."""
    try:
        marks = procs(cmd) if re.search("pgrep|pkill|killall", cmd) else []
    except RecursionError:   # hundreds of nested $(: nobody can say what runs
        return True
    depth, seen = 0, set()
    for m in marks:
        depth = max(0, depth + (m == "open") - (m == "shut"))
        seen = seen | {m} & {"pgrep", "sleep"} if depth else set()
        if m == "kill" or len(seen) > 1:
            return True
    if "pgrep" not in marks:
        return False
    values, bad = [m for m in marks if type(m) is tuple], set()   # bad: variables that may hold a PID of the pgrep

    def known(value):
        found = [PID.fullmatch(p) for p in re.split(r"[\s()]+", value)]
        return all(m and m[1] not in bad for m in found)

    while True:
        more = {name for name, value in values if name not in bad and not known(value)}
        if "" in more or not more:   # "": a kill
            return bool(more)
        bad |= more
