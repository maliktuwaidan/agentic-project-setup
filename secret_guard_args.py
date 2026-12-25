"""secret_guard_args: what the arguments of a command are (a search pattern, program text, a file it uses without
printing it), for agent-secret-guard (decisions 45 and 52). Imported by it and by secret_guard_settings."""
import re

# options that bring the pattern themselves (or mean there is none): the first plain argument is then a file
PATTERN = {**dict.fromkeys(("grep", "egrep", "fgrep", "rg"), r"-[A-Za-z0-9]*[ef]|--(regexp|file|files|type-list)\b"),
           "jq": r"-[A-Za-z]*f|--from-file\b"}
# options that bring the program text (sed, grep: `-e`), a program file, or end the options: no first-word program then
PROGRAM = {**dict.fromkeys(("sed", "grep", "egrep"), r"-[A-Za-z0-9]*[ef]|--(expression|regexp|file)\b|--$"),
           "awk": r"-[A-Za-z]*[efEi]|--"}
BARE = {"sed": "nErsuz", **dict.fromkeys(("grep", "egrep"), "EionchvHqswxFP"), "awk": ""}  # flags that take no value
CLASS = {"space": r"\s", "blank": r"\s", "digit": r"\d", "alnum": r"\w", **dict.fromkeys(("alpha", "upper", "lower"), "a-zA-Z")}
GREP_LONG = set("include exclude exclude-dir glob iglob type type-not max-count label binary-files directories devices sort "
                "sortr max-depth encoding replace threads engine max-filesize ignore-file".split())  # each takes a value
RG_LONG = set("color colors max-columns type-add type-clear pre-glob path-separator field-match-separator "
              "field-context-separator dfa-size-limit regex-size-limit hyperlink-format hostname-bin generate".split())  # in rg too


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


def regex(p, ext, fixed, icase):
    """The search pattern as a Python regex that matches at least what grep or rg does; raises when it cannot be."""
    def token(m):
        t = m.group()
        if t[0] == "[":  # a bracket expression
            return "[" + re.sub(r"(?<!\\)\[", r"\\[", re.sub(r"\[:(\w+):\]", lambda c: CLASS[c.group(1)], t[1:]))
        if t[0] == "\\":
            return "" if t[1] in "<>`'" else t if ext or t[1] not in "|(){}+?" else t[1]
        return t if ext else "\\" + t  # basic: a plain `|` is text, `\|` the operator
    return re.compile(re.escape(p) if fixed else
                      re.sub(r"\\.|\[\^?\]?(?:\[:\w+:\]|[^\]])*\]|[|(){}+?]", token, p), re.I if icase else 0)


def grep_args(v, args):
    """(patterns, context lines, extended?, fixed?, any case?) of a search; None when it prints no line; ValueError on doubt."""
    pats, plain, ctx, ext, fixed, icase, it = [], [], 0, v not in ("grep", "fgrep"), v == "fgrep", v in ("ag", "ack"), iter(args)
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
            if re.match(r"reg|aft|bef|con", name) or name in GREP_LONG or v == "rg" and name in RG_LONG:
                val = val if eq else next(it, "")
                pats += [val] if name.startswith("reg") else []
                ctx = max(ctx, lines(val)) if re.match(r"aft|bef|con", name) else ctx
            ext, fixed = ext or bool(re.match(r"ext|perl|pcre", name)), fixed or bool(re.match(r"fix|lit", name))
            icase = icase or name.startswith(("i", "sm"))  # --ignore-case, --smart-case and what grep takes as short for them
        elif a.startswith("-") and len(a) > 1:
            num = ""
            for j, c in enumerate(a[1:], 2):
                if c in "vfz" or c == "U" and v == "rg":  # rg -U: a match over several lines
                    raise ValueError(a)
                if c in ("ABCemgtTjMrEd" if v == "rg" else "ABCemdD"):  # it takes a value: the rest, or the next word
                    val = a[j:] or next(it, "")
                    pats += [val] if c == "e" else []
                    ctx = max(ctx, lines(val)) if c in "ABC" else ctx
                    break
                if c in "cql" or c == "L" and v != "rg":  # rg -L follows links
                    return None
                num += c if c.isdigit() else ""
                ext, fixed, icase = ext or c in "EP", fixed or c in "FQ", icase or c in "iyS"
            ctx = max(ctx, int(num or 0))
        else:
            plain.append(a)
    pats = pats or plain[:1]
    # a variable, or no pattern at all: not known here. ` ; `: a new line in a quoted pattern, as simple() writes it
    if not pats or any(re.search(r"\$[\w{@*]", p) for p in pats):
        raise ValueError("pattern")
    return [q for p in pats for q in p.split(" ; ")], ctx, ext, fixed, icase
