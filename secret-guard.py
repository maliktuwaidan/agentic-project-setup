#!/usr/bin/env python3
"""agent-secret-guard: PreToolUse hook on Bash (decision 45). Denies a command that names a path the Read() deny
rules protect (user settings.json, plus the project's .claude/settings.json and settings.local.json), and a
recursive search, archive or copy rooted at or above such a path. ls, stat, test, mkdir, chmod, chown, rm, rmdir,
touch and the ssh tools (which use a key without printing it) stay allowed, and so does a file a command uses
without printing it (decision 52, unprinted() below). A speed bump, not a boundary: every
Bash command is allowed (decision 31), so a variable, a script file or an odd glob still reaches the file.
AGENT_SECRET_GUARD=0 turns it off. Fails open: on any error the command runs (a guard bug must never stop all Bash)."""
import fnmatch
import glob
import json
import os
import re
import sys

# both are installed beside this hook
from secret_guard_settings import ENV, deep_shown, env_shown, heredoc_shown, inline_shown, is_settings, to_file
from secret_guard_shell import CLOSE, LITERAL, OPEN, RESET, Late, braces, cuts, simple, within

BUDGET = 8  # seconds; the hook timeout is 10 s, past which the command runs unchecked

META = {"ls", "stat", "test", "[", "mkdir", "chmod", "chown", "rm", "rmdir", "touch", "ssh", "ssh-add", "ssh-keygen", "cd"}
SSH_VAL = set("-b -c -D -E -e -F -I -i -J -L -l -m -O -o -p -Q -R -S -W -w".split())  # ssh options that take a value
WRAP = {"sudo", "env", "command", "rtk", "nice", "time", "nohup", "exec", "xargs"}
ALWAYS_REC = {"rg", "ag", "ack", "tar", "zip", "rsync"}
FLAG_REC = {"grep", "egrep", "fgrep", "cp", "scp"}  # recursive only with -r, -R, -a or --recursive
SEARCH = {"rg", "ag", "ack", "grep", "egrep", "fgrep"}  # with only a pattern, they search the working folder
EXEC = {"-exec", "-execdir", "-ok", "-okdir", "-x", "--exec", "-X", "--exec-batch"}  # find and fd run a command
# options that bring the pattern themselves (or mean there is none): the first plain argument is then a file
PATTERN = {**dict.fromkeys(("grep", "egrep", "fgrep", "rg"), r"-[A-Za-z0-9]*[ef]|--(regexp|file|files|type-list)\b"),
           "jq": r"-[A-Za-z]*f|--from-file\b"}
# options that bring the program text (sed, grep: `-e`), a program file, or end the options: no first-word program then
PROGRAM = {**dict.fromkeys(("sed", "grep", "egrep"), r"-[A-Za-z0-9]*[ef]|--(expression|regexp|file)\b|--$"),
           "awk": r"-[A-Za-z]*[efEi]|--"}
BARE = {"sed": "nErsuz", **dict.fromkeys(("grep", "egrep"), "EionchvHqswxFP"), "awk": ""}  # flags that take no value
GLOB = re.compile(r"[*?\[]")
WORD = re.compile(r"[\s'\"`;&|()<>=,@:]+")
HOME = os.path.expanduser("~")


def rules():
    """[(name?, pattern, rule text, carve-out?, checked for recursive search?)] from every Read() deny rule.
    Name rules (`**/.env`) and project rules (`/conf/x`) are not checked for recursion: every `grep -r` in a
    repo would hit them."""
    cfg = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(HOME, ".claude")
    files = [(os.path.join(cfg, "settings.json"), None)]
    proj = os.environ.get("CLAUDE_PROJECT_DIR")
    if proj:
        files += [(os.path.join(proj, ".claude", n), proj) for n in ("settings.json", "settings.local.json")]
    out = []
    for path, root in files:
        try:
            with open(path) as f:
                deny = json.load(f)["permissions"]["deny"]
        except (OSError, ValueError, KeyError, TypeError):
            continue
        for rule in deny if isinstance(deny, list) else []:
            m = re.fullmatch(r"Read\((.+)\)", rule) if isinstance(rule, str) else None
            if not m:
                continue
            p = m.group(1)
            neg = p.startswith("!")
            if neg and root is not None:
                continue  # a project file is writable from Bash: only the user's own settings may carve out
            p = p.lstrip("!")
            if p.startswith("//"):
                pat = p[1:]
            elif p.startswith("~/"):
                pat = HOME + p[1:]
            elif p.startswith("/"):
                if root is None:
                    continue  # shortcut: user-settings "/path" (relative to the settings file) is not read
                pat = root + p
            else:  # "**/name" and other relative forms: the name in any folder
                rest = p[3:] if p.startswith("**/") else (p[2:] if p.startswith("./") else p)
                if rest.strip("*/") == "":
                    continue  # `Read(**)`: every file; judging Bash by it would stop all work
                out.append(("/" not in rest, rest if "/" not in rest else "*/" + rest, rule, neg, False))
                continue
            if base(False, pat) in ("/", HOME):
                continue  # `Read(//**)`, `Read(~/**)`: same
            out.append((False, pat, rule, neg, not p.startswith("/") or p.startswith("//")))
    return out


def base(name, pat):
    """Absolute folder or file a pattern covers before its first glob, or None for a name rule."""
    if name or pat.startswith("*/"):
        return None
    cut = GLOB.search(pat)
    return (pat[:cut.start()] if cut else pat).rstrip("/") or "/"


def matches(name, pat, path):
    if name:  # glob semantics: `*.key` does not match the dotfile `.key`
        b = os.path.basename(path)
        return fnmatch.fnmatchcase(b, pat) and not (pat.startswith("*") and b.startswith("."))
    return (fnmatch.fnmatchcase(path, pat) or (pat.endswith("/**") and path == base(name, pat))
            or (not GLOB.search(pat) and path.startswith(pat + "/")))  # `Read(~/.ssh)` covers the folder's files


def found(path, lit=False):
    """The files a word names: its glob matches, or the path when it exists (a missing file holds no secret).
    lit: the word is a literal path, no glob (the loose() reading, whose dropped quotes would glob a regex)."""
    if GLOB.search(path) and not lit:  # glob recurses once per wildcard folder: past 64, or on any error, the path as written
        if sum(bool(GLOB.search(c)) for c in path.split("/")) > 64:
            return [path]
        try:
            return glob.glob(path)[:200]
        except (RecursionError, ValueError, OSError):
            return [path]
    return [path] if os.path.lexists(path) else []


def protected(path, rs):
    hit = None
    for name, pat, rule, neg, _ in rs:
        if matches(name, pat, path):
            if neg:
                return None
            hit = hit or rule
    return hit


def above(root, rs):
    """Rule whose anchored path lies at or under root (a recursive read of root reaches it)."""
    r = root.rstrip("/") + "/"
    for name, pat, rule, neg, deep in rs:
        b = base(name, pat)
        if deep and not neg and b and (b == root or b.startswith(r)):
            return rule
    return None


def expand(word, cwd):
    p = os.path.normpath(os.path.join(cwd, os.path.expanduser(os.path.expandvars(word))))
    return "/" + p.lstrip("/") if p.startswith("//") else p  # normpath keeps a leading `//`


def pattern_arg(v, args):
    """Index of the one argument that is search text or a jq program, never a file; None when not sure (it is then
    checked like any word). A `$(...)` inside it still runs, so such an argument counts as not sure."""
    if v not in PATTERN or any(re.match(PATTERN[v], a) for a in args):
        return None
    i = next((i for i, a in enumerate(args) if not a.startswith("-")), None)
    return None if i is None or " ( " in args[i] else i


def program_args(v, args):
    """Indexes of the arguments that are sed, grep or awk program text: each `-e` value (sed, grep), else the first plain
    argument when only BARE flags come before it (an option value is no program). Never one that can start a shell,
    which would glob a piece of it: an awk `|`; for sed none at all when any of its program (it joins every `-e`, an
    attached `-eX`, `--expression=X`) holds an `e`, or a `-f` file brings part of it."""
    if v not in PROGRAM or any(re.match(r"-[A-Za-z0-9]*f|--file\b", a) for a in args):
        return set()
    if any(re.match(PROGRAM[v], a) for a in args):
        opt = r"-[A-Za-z0-9]*e|--(expression|regexp)" if v != "awk" else "$^"  # awk -e: gawk only, left out
        idx = {i + 1 for i, a in enumerate(args[:-1]) if re.fullmatch(opt, a)}
    else:
        i = next((i for i, a in enumerate(args) if not a.startswith("-")), len(args))
        idx = {i} if i < len(args) and all(a[1:] and set(a[1:]) <= set(BARE[v]) for a in args[:i]) else set()
    opts = [re.sub(r"^--[^=]*=?|^-[nErsuz]*.", "", a) for a in args if a.startswith("-")]  # the text after the option
    if v == "sed" and any("e" in t for t in opts + [args[i] for i in idx]):
        return set()
    return {i for i in idx if not (v == "awk" and "|" in args[i])}


def unprinted(v, args):
    """Indexes of the arguments that name a file the command uses without printing it (decision 52): the arguments after
    `git check-ignore|ls-files` (names only), every argument of `openssl x509` (a certificate), the file after `curl --cacert`, and
    the `--env-file` of `docker compose` (not `config`, which prints the values) and of `node` (not with -e or -p)."""
    plain = [a for a in args if not a.startswith("-")]
    if v == "git":
        i = 0
        while i < len(args) and args[i].startswith("-"):
            i += 2 if args[i] in ("-C", "-c", "--git-dir", "--work-tree") else 1
        # only what follows the subcommand: an option before it (`-c core.pager=...`) can run a command
        return set(range(i + 1, len(args))) if args[i:i + 1] and args[i] in ("check-ignore", "ls-files") else set()
    if v == "openssl":
        return set(range(len(args))) if plain[:1] == ["x509"] else set()
    if v == "curl":
        opts = ("--cacert", "--capath")
    elif (v == "docker" and plain[:1] == ["compose"] or v == "docker-compose") and not {"config", "convert"} & set(plain):
        opts = ("--env-file",)
    elif v in ("node", "nodejs") and not any(re.match(r"-[ep]$|--(eval|print)\b", a) for a in args):
        opts = ("--env-file", "--env-file-if-exists")
    else:
        return set()
    return ({i + 1 for i, a in enumerate(args) if a in opts}
            | {i for i, a in enumerate(args) if a.split("=", 1)[0] in opts and "=" in a and v != "curl"})


def pieces(words, git, prog=()):
    """Path candidates inside each word (`python3 -c "open('<path>')"`, `@file`, `ref:path`, `-fPATH`); `prog`: the
    positions of program words (program_args)."""
    skip = False
    for n, w in enumerate(words):
        if skip or (git and re.match(r"-m.|--message=", w)):  # a commit message is prose, not a path
            skip = False
            continue
        if git and w in ("-m", "--message"):
            skip = True
            continue
        for b in braces(w):
            # a space, `(` or `)` inside a word: it was quoted, the shell expands no glob in there (`.*` is a regex,
            # not `~/.*`). segments() cuts an unquoted `(` or `)` off as its own word, so `(cat .*)` is still judged.
            quoted = re.search(r"[\s()]", b)
            if n in prog and not quoted:  # program text is a quoted regex; unquoted, the shell globs the whole word
                quoted = True
                if GLOB.search(b):
                    yield w, b
            for p in WORD.split(b):
                if quoted and re.fullmatch(r"[.*?+^$/\\]+", p):
                    continue
                if re.fullmatch(r"-[A-Za-z].+", p):
                    p = p[2:]
                if p and not p.startswith("-"):
                    yield w, p


def verb(words):
    i = 0
    while i < len(words) and (re.fullmatch(r"\w+=.*", words[i]) or words[i] in WRAP or
                              (i and words[i - 1] in WRAP and words[i].startswith("-"))):
        i += 1
    # an empty command word (`"$(echo cat)" f`) is still a command, judged by its arguments
    return ((os.path.basename(words[i]) or '""') if i < len(words) else ""), words[i + 1:]


def said(v, w, piece, path):
    """`v` argument `w` (as written, cut), the piece of it that names a path, and the path it resolves to: command text
    and file names only, never file content."""
    cut = lambda s, n=80: s if len(s) <= n else s[:n - 3] + "..."
    via = f" (its piece `{cut(piece)}`)" if piece != w else ""
    to = f" (resolves to {cut(path, 200)})" if path != w else ""
    return f"`{v}` argument `{cut(w)}`{via}{to}"


def check(cmd, cwd, rs):
    """Each reading cuts() gives, up to a RESET, judged on its own. From LITERAL on (the last, loose() reading) words
    are judged as literal paths."""
    segs, lit = [], False
    if heredoc_shown(cmd, cwd):
        return f"the inline script {ENV}"
    for s in cuts(cmd) + [RESET]:
        if s not in (RESET, LITERAL):
            segs.append(s)
            continue
        try:
            why = judge(segs, cwd, rs, lit)
        except Exception:  # every reading holds the crashing word: skipping it would leave the rest unjudged
            why = "the guard could not check this command; split or simplify it"
        if why:
            return why
        segs, lit = [], lit or s == LITERAL
    return None


def judge(segs, cwd, rs, lit=False):
    lister, saved = [], []  # lister: roots of a `find`/`fd` whose names may be piped into `xargs`
    cmd = at = None  # the last command and its place: a `<` or `>` segment after it is its redirect (simple())
    for n, words in enumerate(segs):
        if words == [">"]:
            continue
        if words in (OPEN, CLOSE):  # a substitution body runs in a subshell: its cd and find roots stay in it
            if words == OPEN:
                saved.append((cwd, lister))
            elif saved:
                cwd, lister = saved.pop()
            continue
        v, args = verb(words)
        if v != "<":
            cmd, at = (v, args), n
        if not v:
            continue
        if v in ("bash", "sh", "zsh", "dash") and "settings" in " ".join(args):
            segs += [s for i, a in enumerate(args[:-1]) if re.fullmatch(r"-\w*c", a) for s in simple(args[i + 1])]
        rest = args
        while v == "ssh":  # the words after the host run remotely: judge them as a command of their own, once for
            i = 0          # a chain (`ssh h ssh h cmd`): this command judges all of its words, rejudging is quadratic
            while i < len(rest) and rest[i].startswith("-"):
                i += 2 if rest[i] in SSH_VAL else 1
            rest = rest[i + 1:]
            if verb(rest)[0] != "ssh":
                segs.append(rest)
                break
            rest = verb(rest)[1]
        plain = [a for a in args if not a.startswith("-")]
        skip = pattern_arg(v, args)
        drop = unprinted(v, args) | ({skip} if skip is not None else set())
        kept = [i for i in range(len(args)) if i not in drop]
        named = words[:len(words) - len(args)] + [args[i] for i in kept]
        prog = program_args(v, args)
        prog = {len(named) - len(kept) + k for k, i in enumerate(kept) if i in prog}
        paths = [(w, p, expand(p, cwd)) for w, p in pieces(named, v == "git", prog)]
        if v not in META:
            for w, p, e in paths:
                for f in found(e, lit):
                    rule = protected(f, rs)
                    if rule:
                        return f"{said(v, w, p, f)} is protected by {rule}"
                    if not lit and is_settings(f) and env_shown(*cmd, f) and not to_file(segs, at):
                        return f"{said(v, w, p, f)} {ENV}"
        if not lit and inline_shown(v, args, cwd) and not to_file(segs, at):
            return f"the inline script {ENV}"
        if v == "cd":  # later segments run in the new folder (`cd repo && grep -r x .`)
            cwd = expand(plain[0], cwd) if plain and plain[0] != "-" else HOME
        # whole arguments only: a piece of a pattern (`'a\|claude -p "/'`) is not a folder
        pat = v in SEARCH and len(plain) > 1 and not any(re.fullmatch(r"-\w*[ef]\w*|--(regexp|file)(=.*)?", a) for a in args)
        roots = [(a, expand(a, cwd)) for a in plain[pat:]]  # the first plain argument is then the pattern
        flat = " ".join(args)
        rec = (v in ALWAYS_REC or (v in FLAG_REC and (any(re.fullmatch(r"-\w*[rRa]\w*|--recursive", a) for a in args)
                                                      or "-d recurse" in flat or "--directories=recurse" in flat))
               or (v in ("find", "fd") and any(a in EXEC for a in args))
               or (words[0] == "xargs" and lister))
        if rec:
            roots += (([("(none: the working folder)", cwd)] if v in SEARCH and len(plain) < 2 else [])
                      + ([(f"{a} (a find/fd root piped in)", r) for a, r in lister] if words[0] == "xargs" else []))
            for a, r in roots:
                rule = above(r, rs)
                if rule:
                    return f"{said(v, a, a, r)} reaches a path protected by {rule}"
                deep = v in SEARCH and words[0] != "xargs" and not to_file(segs, at) and deep_shown(v, args, r, cwd)
                if deep:
                    return f"{said(v, a, a, deep)} {ENV}"
        lister = roots if v in ("find", "fd") else lister if v == "<" else []  # `<`: a read redirect (simple())
    return None


def main():
    if os.environ.get("AGENT_SECRET_GUARD") == "0":
        return
    ev = json.load(sys.stdin)
    if ev.get("tool_name") != "Bash":
        return
    cmd = (ev.get("tool_input") or {}).get("command") or ""
    rs = rules()
    # a long scan would pass the hook timeout and the command would run unchecked
    try:
        why = ("a command over 64 KB cannot be checked" if len(cmd) > 64 * 1024  # 7 days of real use: 4.4 KB at most
               else within(BUDGET, check, cmd, ev.get("cwd") or os.getcwd(), rs)) if rs else None
    except Late:
        why = "command too complex to check in time; split it"
    if why:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
            "permissionDecisionReason": f"agent-secret-guard: {why}. Never read a secret value; a command that "
            "needs one gets it with `agent-secrets run --only NAME -- <cmd>`. ls, stat, test, chmod and mkdir on "
            "it are fine. Do not work around this; ask the owner if the file is not a secret."}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:  # fail open, no traceback
        pass
    sys.exit(0)
