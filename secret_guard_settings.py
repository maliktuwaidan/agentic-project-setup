"""secret_guard_settings: can a command print the `env` values of a Claude settings file? Imported by agent-secret-guard.
No Read() rule covers that file: agents read and edit its other keys all the time, so only a command whose output can
include the values is denied. A speed bump like the rest of the guard: a variable, a copy or a script file gets past."""
import os
import re
from itertools import takewhile

ENV = ("can print the values of the `env` block in a Claude settings file. Key names: `jq '.env | keys' <file>`; "
       "another part: `jq '.hooks' <file>`")
SETTINGS = re.compile(r"\.claude\W+settings(\.local)?\.json")
CODE = r"(?:python[\d.]*|node|nodejs|bun|deno|perl|ruby|php)"
HEREDOC = re.compile(r"\b" + CODE + r"\b[^\n;|&<]*<<-?\s*['\"]?(\w+)([^\n]*)\n")
KEYED = re.compile(r"load\(open\([^()]*\)\)(\[|\.get\()['\"](?!env['\"])")  # json.load(open(f))['hooks']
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


def code_shown(text, cwd):
    """Code that names a settings file and prints, other than one key read straight from `json.load(open(f))`."""
    text = KEYED.sub("", text)
    return bool(OUTPUT.search(text)
                and (SETTINGS.search(text) or os.path.basename(cwd) == ".claude" and "settings" in text))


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


def grep_shown(args):
    """shortcut: judged by the pattern text (secret-like words, no 3-letter word) and context flags, not by its matches;
    judge the matches if a real leak gets past."""
    if any(re.match(r"-[A-Za-z]*[cqlL]|--(count|quiet|silent|files-with)", a) for a in args):
        return False
    if any(re.match(r"-[A-Za-z]*([ABCvfz]|\d)|--(context|after|before|invert|file\b|null-data|passthru)", a) for a in args):
        return True
    pat = " ".join(a for a in args if not SETTINGS.search(a) and not re.fullmatch(r"-\w*|--[\w-]+", a))
    return bool(re.search(r"env|token|key|secret|passw|auth|api|cred", pat, re.I) or not re.search(r"[A-Za-z]{3}", pat))


def env_shown(v, args):
    """This command, given a settings file as an argument or on stdin, can print its env values."""
    if v == "bypass" and args:  # `rtk bypass cat f`
        v, args = os.path.basename(args[0]), args[1:]
    if v in ("jq", "yq", "gojq", "jaq"):
        return jq_shown(args)
    if v in ("grep", "egrep", "fgrep", "rg", "ag", "ack"):
        return grep_shown(args)
    if v == "sed" and any(re.match(r"-[nErsuz]*i|--in-place", a) for a in args):
        return False
    if v in ("perl", "ruby"):  # -n, -p: the file is the input of the inline code
        return any(re.match(r"-[A-Za-z0-9]*[np][A-Za-z0-9]*e$|-[np]$", a) for a in args)
    return v in SHOW or not v or "json.tool" in args  # no command: `$(< file)`
