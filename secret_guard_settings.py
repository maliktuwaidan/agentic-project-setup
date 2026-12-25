"""secret_guard_settings: can a command print the `env` values of a Claude settings file? Imported by agent-secret-guard.
No Read() rule covers that file: agents read and edit its other keys all the time, so only a command whose output can
include the values is denied. A speed bump like the rest of the guard: a variable, a copy or a script file gets past."""
import fnmatch
import json
import os
import re
from itertools import takewhile

from secret_guard_shell import braces  # installed beside this file

ENV = ("can print the values of the `env` block in a Claude settings file. Key names: `jq '.env | keys' <file>`; "
       "another part: `jq '.hooks' <file>`")
SETTINGS = re.compile(r"\.claude\W+settings(\.local)?\.json")
CODE = r"(?:python[\d.]*|node|nodejs|bun|deno|perl|ruby|php)"
HEREDOC = re.compile(r"\b" + CODE + r"\b[^\n;|&<]*<<-?\s*['\"]?(\w+)([^\n]*)\n")
NAMED = re.compile(r"(?<![\w./~${}-])[\w./~${}-]*settings(?:\.local)?\.json")  # the lookbehind: one try per word
KEY = r"['\"](?!env['\"])[\w.$-]+['\"]\s*(?=[\],)])"
NEST = r"[^()]*(?:\([^()]*(?:\([^()]*\)[^()]*)*\)[^()]*)*"  # text with parens, two deep
LOAD = r"json\.loads?\(" + NEST + r"\)"
START = r"(?m)(?:^|(?<=;)|(?<=[\w)\]]:)|(?<=-c\s))\s*"  # a statement starts here, so `f(a=json.load(...))` is none
KEYED = re.compile(LOAD + r"\s*(?:\[|\.get\()\s*" + KEY)  # json.load(open(f))['hooks']
BOUND = re.compile(START + r"(\w+)\s*=\s*" + LOAD)
UNUSED = re.compile(START + LOAD + r"\s*(?=;|$)")
WRITE = re.compile(r"\bopen\(" + NEST + r",\s*(?:mode\s*=\s*)?['\"](?:[wx]\+?b?|ab?)['\"]")
HANDLE = re.compile(r"\bopen\(" + NEST + r"\)\s+as\s+(\w+)|" + START[4:] + r"(\w+)\s*=\s*open\(" + NEST + r"\)", re.M)
READS = re.compile(r"\bload|\.read|readlines|readFile|\bopen\(|\bcat\b|\b(?:exec|eval|vars|locals|globals)\(|subprocess"
                   r"|popen|system\(|import_module|linecache|fileinput")
CLASS = {"space": r"\s", "blank": r"\s", "digit": r"\d", "alnum": r"\w", **dict.fromkeys(("alpha", "upper", "lower"), "a-zA-Z")}
GREP_LONG = set("include exclude exclude-dir glob iglob type type-not max-count label binary-files directories devices sort "
                "sortr max-depth encoding replace threads engine max-filesize ignore-file".split())  # each takes a value
OUTPUT = re.compile(r"print|put|write|log|say|echo|stdout|stderr|exec|system")
SHOW = set("cat bat batcat head tail less more most tac nl sed awk gawk mawk cut paste sort uniq strings base64 xxd od "
           "hexdump column fold rev tee diff read json".split())  # read, json: `rtk read`, `rtk json`
# `.env | keys` and its kin, to the end of the stage: `.env | keys, .X` still reads a value
KEYS = re.compile(r"\.env\??\s*(?://\s*\{\s*\}\s*)?(\)?)\s*\|\s*(?:keys|keys_unsorted|length|type|has\(\s*\))\s*"
                  r"(?:\[\s*\])?\s*(?=$|[|)\]}])")
ROOT = re.compile(r"(?<![\w.])\.(?!env\b)[A-Za-z_]\w*(\.[A-Za-z_]\w*)*")  # a path from the root to another key
NAMES = re.compile(r"(?<![\w.$@])(keys|keys_unsorted|length|type|has|empty|not|and|or|null|true|false)\b")


def is_settings(path):
    """A Claude settings file that has an `env` block."""
    d, name = os.path.split(path)
    if name not in ("settings.json", "settings.local.json") or not (
            os.path.basename(d) == ".claude" or d == (os.environ.get("CLAUDE_CONFIG_DIR") or "-").rstrip("/")):
        return False
    try:
        with open(path) as f:
            return '"env"' in f.read()
    except (OSError, ValueError):
        return False


def to_file(segs, at):
    """The command at segs[at] writes its stdout to a file: simple() puts a `>` segment after it."""
    return [">"] in takewhile(lambda s: s[:1] in (["<"], [">"]), segs[at + 1:])


def usual(cwd):
    """The folders where a Claude settings file is looked for when only a part of its path is known."""
    proj, cfg = os.environ.get("CLAUDE_PROJECT_DIR"), os.environ.get("CLAUDE_CONFIG_DIR")
    return ([os.path.join(cwd, ".claude"), os.path.expanduser("~/.claude")] + ([os.path.join(proj, ".claude")] if proj else [])
            + ([cfg.rstrip("/")] if cfg else []))


def names_env(text, cwd):
    """A settings file the code names has an `env` block. A path written in full is judged as it is; one built from
    parts (`home + '/.claude/settings.json'`) is looked up in the usual folders; an unknown variable counts as yes."""
    away = re.search(r"home|user|environ|\.claude\W{2,}settings", text, re.I)
    for n in NAMED.findall(text) or ["settings.json", "settings.local.json"]:
        p = os.path.expandvars(os.path.expanduser(n))
        if re.search(r"[${}]", p):
            return True
        own = os.path.normpath(os.path.join(cwd, p))
        files = [own]
        if re.match(r"(/?\.claude/)?settings", p) or p[0] != "/" and not os.path.lexists(own):
            files += [os.path.join(d, os.path.basename(p))
                      for d in (usual(cwd) if away or not os.path.lexists(own) else usual(cwd)[:1])]
        if any(map(is_settings, files)):
            return True
    return False


def other_keys(text):
    """Every load of the settings is unused, or read by literal keys other than `env` only (straight from the load or
    through the name it is bound to), and the code reads no file in another way."""
    if re.search(r"['\"]env\\?['\"]", text):
        return False
    left = KEYED.sub(" ", text)
    names = set(BOUND.findall(left))
    left = UNUSED.sub(" ", BOUND.sub(" ", left))
    if left == text:
        return False
    left = WRITE.sub(" ", left)
    names |= {n for m in HANDLE.findall(left) for n in m if n}  # `with open(f) as h`: h may not be used either
    left = HANDLE.sub(" ", left)
    for n in names:
        left = re.sub(rf"\b{n}(?:\[|\.(?:get|setdefault|pop)\()\s*{KEY}|\b(?:list|len|sorted)\({n}(?:\.keys\(\))?\)"
                      rf"|\b{n}\.keys\(\)|\bin {n}\b(?!\s*[.\[(])|\bjson\.dump\({n}\s*,(?!\s*sys\.)"
                      rf"|(?<!stdout)(?<!stderr)\.write(?:_text)?\(json\.dumps\({n}\b", " ", left)
        if re.search(rf"(?<![\w.'\"/-]){n}(?![\w'\"/-])", left):
            return False
    return not READS.search(left)


def code_shown(text, cwd):
    """Code that names a settings file with an env block and prints more than its other keys."""
    return bool(OUTPUT.search(text)
                and (SETTINGS.search(text) or os.path.basename(cwd) == ".claude" and "settings" in text)
                and names_env(text, cwd) and not other_keys(text))


def heredoc_shown(cmd, cwd):
    """code_shown() for the script a heredoc feeds to an interpreter."""
    for _, m in zip(range(20), HEREDOC.finditer(cmd)):  # shortcut: the first 20, for the hook timeout
        end = cmd.find("\n" + m.group(1), m.end() - 1)
        if not re.search(r"(?<![2&])>\s*[^&\s]", m.group(2)) and code_shown(cmd[m.start():end if end > 0 else len(cmd)], cwd):
            return True
    return False


def inline_shown(v, args, cwd):
    """code_shown() for `python3 -c`, `node -e` and the like; what a script file prints is not known here."""
    return bool(re.fullmatch(CODE, v) and any(re.match(r"-[A-Za-z0-9]*[ceEpr]$|--(eval|print)\b|eval$", a) for a in args)
                and code_shown(" ".join(args), cwd))


def one_key(p, obj=False):
    """The first stage of a jq program (what runs on the whole file) reads only keys other than `env`, or key names;
    later stages see only what it let through. Anything not understood counts as no. obj: the inside of `{...}`."""
    out, depth, start = "", 0, 0
    for i, c in enumerate(p):
        if c in "([{":
            start = start if depth else i + 1
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth < 0 or not depth and not one_key(p[start:i], p[start - 1] == "{"):
                return False
            out += "" if depth else " 0 "
        elif not depth:
            if c == "|" and p[i + 1:i + 2] != "=":
                break
            out += c
    if obj:  # `{a, b: .c}` is `{a: .a, b: .c}`
        out = re.sub(r"(?<![\w.$])\w+\s*:", " ", re.sub(r"(^|,)\s*(\w+)\s*(?=,|$)", r"\1 .\2", out))
    out = re.sub(r"\$(?!ENV\b|__)\w+", " ", NAMES.sub(" ", ROOT.sub(" ", out)))
    return not depth and not re.search(r"[^\s\d,:+*/<>?-]", re.sub(r"[!<>=]=", " ", out))


def jq_shown(args):
    i = 0
    while i < len(args) and args[i].startswith("-"):
        if re.match(r"-[A-Za-z]*f|--from-file\b", args[i]):
            return True
        i += {"--arg": 3, "--argjson": 3, "--indent": 2, "-L": 2}.get(args[i], 1)
    p = args[i] if i < len(args) else "."
    if len(p) > 4000 or {"--slurpfile", "--rawfile"} & set(args):
        return True
    p = re.sub(r'(?<=\.)"(\w+)"', r"\1", re.sub(r'\.?\[\s*"(\w+)"\s*\]', r".\1", p))  # `.["x"]`, `."x"` -> `.x`
    p = re.sub(r'"(?:[^"\\]|\\[^(])*"', " ", p)  # a string; one with `\(...)` in it stays, and counts as not understood
    return not one_key(re.sub(r"\bdel\(\s*\.env\s*\)", " 0 ", KEYS.sub(r" 0 \1", p)))


def env_lines(text):
    """Numbers of the lines that hold a value of an `env` block; on doubt every line."""
    out = set()
    for m in re.finditer(r'"env"\s*:\s*', text):
        try:
            end = json.JSONDecoder().raw_decode(text, m.end())[1]
        except ValueError:
            return set(range(text.count("\n") + 1))
        inner = text[m.end() + 1:end - 1]  # without its braces: the line `"env": {` alone holds no value
        if inner.strip():
            a = text.count("\n", 0, end - 1 - len(inner.lstrip()))
            out |= set(range(a, a + inner.strip().count("\n") + 1))
    return out


def regex(p, ext, fixed):
    """The search pattern as a Python regex that matches at least what grep or rg does; raises when it cannot be."""
    def token(m):
        t = m.group()
        if t[0] == "[":  # a bracket expression
            return "[" + re.sub(r"(?<!\\)\[", r"\\[", re.sub(r"\[:(\w+):\]", lambda c: CLASS[c.group(1)], t[1:]))
        if t[0] == "\\":
            return "" if t[1] in "<>`'" else t if ext or t[1] not in "|(){}+?" else t[1]
        return t if ext else "\\" + t  # basic: a plain `|` is text, `\|` the operator
    return re.compile(re.escape(p) if fixed else
                      re.sub(r"\\.|\[\^?\]?(?:\[:\w+:\]|[^\]])*\]|[|(){}+?]", token, p), re.I)


def grep_args(v, args):
    """(patterns, context lines, extended?, fixed?) of a search; None when it prints no line; ValueError on doubt."""
    pats, plain, ctx, ext, fixed, it = [], [], 0, v not in ("grep", "fgrep"), v == "fgrep", iter(args)
    lines = lambda n: int(n) if n.isdigit() else 10 ** 9
    for a in it:
        if a == "--":
            plain += it
        elif a.startswith("--"):
            name, eq, val = a[2:].partition("=")
            if re.match(r"count|quiet|silent|files", name):
                return None
            if re.match(r"inv|file$|null-data|passthru|pre$|multiline", name):
                raise ValueError(a)
            if re.match(r"reg|aft|bef|con", name) or name in GREP_LONG:
                val = val if eq else next(it, "")
                pats += [val] if name.startswith("reg") else []
                ctx = max(ctx, lines(val)) if re.match(r"aft|bef|con", name) else ctx
            ext, fixed = ext or bool(re.match(r"ext|perl|pcre", name)), fixed or bool(re.match(r"fix|lit", name))
        elif a.startswith("-") and len(a) > 1:
            num = ""
            for j, c in enumerate(a[1:], 2):
                if c in "vfz":
                    raise ValueError(a)
                if c in ("ABCemgtTjMrEd" if v == "rg" else "ABCemdD"):  # it takes a value: the rest, or the next word
                    val = a[j:] or next(it, "")
                    pats += [val] if c == "e" else []
                    ctx = max(ctx, lines(val)) if c in "ABC" else ctx
                    break
                if c in "cql" or c == "L" and v != "rg":  # rg -L follows links
                    return None
                num += c if c.isdigit() else ""
                ext, fixed = ext or c in "EP", fixed or c in "FQ"
            ctx = max(ctx, int(num or 0))
        else:
            plain.append(a)
    pats = pats or plain[:1]
    # a variable, or no pattern at all: not known here. ` ; `: a new line in a quoted pattern, as simple() writes it
    if not pats or any(re.search(r"\$[A-Za-z_{]", p) for p in pats):
        raise ValueError("pattern")
    return [q for p in pats for q in p.split(" ; ")], ctx, ext, fixed


def grep_shown(v, args, path):
    """A match, or its context (taken both ways), reaches a line of the env block. On doubt yes."""
    try:
        got = grep_args(v, args)
        if not got:
            return False
        with open(path) as f:
            text = f.read()
        hot = env_lines(text)
        near = [s for i, s in enumerate(text.split("\n")) if any(abs(i - h) <= got[1] for h in hot)]
        return any(regex(p, *got[2:]).search(s) for p in got[0] for s in near)
    except (re.error, KeyError, ValueError, OSError):
        return True


def deep_shown(v, args, root, cwd):
    """The settings file below `root` whose env lines a recursive search prints, or None. shortcut: the usual folders,
    no walk of the tree; walk it if a leak from a nested project gets past."""
    vals = {}
    for a, b in zip(args, args[1:] + [""]):
        m = re.fullmatch(r"(--include|--exclude-dir|--exclude|--i?glob|--type|-g|-t)(?:=(.*))?", a)
        if m and (v == "rg" or m.group(1).startswith(("--in", "--ex"))):
            vals.setdefault(m.group(1).replace("--iglob", "-g").replace("--glob", "-g").replace("--type", "-t"), []).append(
                m.group(2) if m.group(2) is not None else b)
    fits = lambda name, gs: any(fnmatch.fnmatchcase(name, b.split("/")[-1]) for g in gs for b in braces(g))
    only = vals.get("--include", []) + [g for g in vals.get("-g", []) if not g.startswith("!")]
    hidden = v not in ("rg", "ag") or any(re.match(r"-[A-Za-z]*[.u]|--(hidden|unrestricted)", a) for a in args)
    top = root.rstrip("/") + "/"
    for d in [root, os.path.join(root, ".claude")] + usual(cwd):
        if d != root and (not d.startswith(top) or not hidden or fits(".claude", vals.get("--exclude-dir", []))):
            continue
        for name in ("settings.json", "settings.local.json"):
            if (only and not fits(name, only) or fits(name, vals.get("--exclude", []))
                    or "-t" in vals and "json" not in vals["-t"]):
                continue
            f = os.path.join(d, name)
            if is_settings(f) and grep_shown(v, args, f):
                return f
    return None


def env_shown(v, args, path):
    """This command, given a settings file as an argument or on stdin, can print its env values."""
    if v == "bypass" and args:  # `rtk bypass cat f`
        v, args = os.path.basename(args[0]), args[1:]
    if v in ("jq", "yq", "gojq", "jaq"):
        return jq_shown(args)
    if v in ("grep", "egrep", "fgrep", "rg", "ag", "ack"):
        return grep_shown(v, args, path)
    if v == "sed" and any(re.match(r"-[nErsuz]*i|--in-place", a) for a in args):
        return False
    if v in ("perl", "ruby"):  # -n, -p: the file is the input of the inline code
        return any(re.match(r"-[A-Za-z0-9]*[np][A-Za-z0-9]*e$|-[np]$", a) for a in args)
    return v in SHOW or not v or "json.tool" in args  # no command: `$(< file)`
