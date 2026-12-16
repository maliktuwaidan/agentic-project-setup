#!/usr/bin/env python3
"""agent-secret-guard: PreToolUse hook on Bash (decision 45). Denies a command that names a path the Read() deny
rules protect (user settings.json, plus the project's .claude/settings.json and settings.local.json), and a
recursive search, archive or copy rooted at or above such a path. ls, stat, test, mkdir, chmod, chown, rm, rmdir,
touch and the ssh tools (which use a key without printing it) stay allowed. A speed bump, not a boundary: every
Bash command is allowed (decision 31), so a variable, a script file or an odd glob still reaches the file.
AGENT_SECRET_GUARD=0 turns it off. Fails open: on any error the command runs (a guard bug must never stop all Bash)."""
import fnmatch
import glob
import json
import os
import re
import shlex
import sys

META = {"ls", "stat", "test", "[", "mkdir", "chmod", "chown", "rm", "rmdir", "touch", "ssh", "ssh-add", "ssh-keygen"}
WRAP = {"sudo", "env", "command", "rtk", "nice", "time", "nohup", "exec", "xargs"}
ALWAYS_REC = {"rg", "ag", "ack", "tar", "zip", "rsync"}
FLAG_REC = {"grep", "egrep", "fgrep", "cp", "scp"}  # recursive only with -r, -R, -a or --recursive
SEARCH = {"rg", "ag", "ack", "grep", "egrep", "fgrep"}  # with only a pattern, they search the working folder
EXEC = {"-exec", "-execdir", "-ok", "-okdir", "-x", "--exec", "-X", "--exec-batch"}  # find and fd run a command
GLOB = re.compile(r"[*?\[]")
SEGMENT = re.compile(r"\$\(|`|[()]|;|&&|\|\||\||&|\n")
WORD = re.compile(r"[\s'\"`;&|()<>=,]+")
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
    return fnmatch.fnmatchcase(path, pat) or (pat.endswith("/**") and path == base(name, pat))


def found(path):
    """The files a word names: its glob matches, or the path when it exists (a missing file holds no secret)."""
    if GLOB.search(path):
        return glob.glob(path)[:200]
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
    if word == "~" or word.startswith("~/"):
        word = HOME + word[1:]
    for v in ("${HOME}", "$HOME"):
        if word.startswith(v):
            word = HOME + word[len(v):]
    return os.path.normpath(os.path.join(cwd, word))


def segments(cmd):
    """Word lists, one per simple command, quotes respected; `$(`, backticks and new lines start a new one."""
    s = cmd.replace("$(", " ( ").replace("`", " ( ").replace("\n", " ; ")
    try:
        lx = shlex.shlex(s, posix=True, punctuation_chars=";&|()<>")
        lx.whitespace_split = True
        lx.commenters = ""  # a `#` would hide the rest: new lines are `;` here, so a comment ran to the end
        toks = list(lx)
    except ValueError:  # unbalanced quotes: split on the operators, quotes ignored
        return [seg.split() for seg in SEGMENT.split(cmd)]
    segs, cur = [], []
    for t in toks:
        if t and set(t) <= set(";&|()<>"):
            if any(c in ";|()" for c in t) or t in ("&", "&&"):
                segs.append(cur)
                cur = []
            continue  # a redirection (`<`, `>`, `2>&1`): the next word is still a path
        cur.append(t)
    return segs + [cur]


def verb(words):
    i = 0
    while i < len(words) and (re.fullmatch(r"\w+=.*", words[i]) or words[i] in WRAP or
                              (i and words[i - 1] in WRAP and words[i].startswith("-"))):
        i += 1
    return (os.path.basename(words[i]) if i < len(words) else ""), words[i + 1:]


def check(cmd, cwd, rs):
    lister = []  # roots of a `find`/`fd` whose names may be piped into `xargs`
    for words in segments(cmd):
        v, args = verb(words)
        if not v:
            continue
        plain = [a for a in args if not a.startswith("-")]
        # every piece of every word: in `python3 -c "open('<path>')"` the path sits inside one word
        paths = [expand(p, cwd) for w in words for p in WORD.split(w) if p and not p.startswith("-")]
        if v not in META:
            for p in paths:
                for f in found(p):
                    rule = protected(f, rs)
                    if rule:
                        return f"{f} is protected by {rule}"
        if v == "cd":  # later segments run in the new folder (`cd repo && grep -r x .`)
            cwd = expand(plain[0], cwd) if plain and plain[0] != "-" else HOME
        # whole arguments only: a piece of a pattern (`'a\|claude -p "/'`) is not a folder
        roots = [expand(a, cwd) for a in plain]
        flat = " ".join(args)
        rec = (v in ALWAYS_REC or (v in FLAG_REC and (any(re.fullmatch(r"-\w*[rRa]\w*|--recursive", a) for a in args)
                                                      or "-d recurse" in flat or "--directories=recurse" in flat))
               or (v in ("find", "fd") and any(a in EXEC for a in args))
               or (words[0] == "xargs" and lister))
        if rec:
            roots += ([cwd] if v in SEARCH and len(plain) < 2 else []) + (lister if words[0] == "xargs" else [])
            for r in roots:
                rule = above(r, rs)
                if rule:
                    return f"`{v}` over {r} reaches a path protected by {rule}"
        lister = roots if v in ("find", "fd") else []
    return None


def main():
    if os.environ.get("AGENT_SECRET_GUARD") == "0":
        return
    ev = json.load(sys.stdin)
    if ev.get("tool_name") != "Bash":
        return
    cmd = (ev.get("tool_input") or {}).get("command") or ""
    rs = rules()
    why = check(cmd, ev.get("cwd") or os.getcwd(), rs) if rs else None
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
