"""hiccup_gaps: detections added from the 2026-12-29 retro. Imported by hiccup_more; its TRIGGERS rows join hiccup_rules.TRIGGERS."""
import functools, os, re

TRIGGERS = {"A15": (1, "G", "refused by the CPU gate"), "A16": (2, "G", "calls with no verdict, to send again"),
            "A17": (1, "GP", "failure hidden in a good call")}
# A15: from the start of the result, after the hook prefix at most: another hook that quotes the text, or a file that holds it, does not count
GATE = re.compile(r"\s*(<\w+>\s*)?(PreToolUse:\S+ hook error: )?CPU gate: (waited \d+ s in the queue|not started, memory is low)")

# A8: the CPU gate's log of waits (cpu-gate.sh, hold), one line each: <epoch of the end> <seconds> <tool> <program> started|held
HOLDS = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local/state"), "agent-stack", "cpu-holds.log")
HOLD = re.compile(r"(\d{1,11}) (\d{1,7}) (\S+) (\S+) (?:started|held)")
PROGRAM = re.compile(r"(?:rtk\s+)?(?:[\w./~-]*/)?([a-z][a-z0-9_.-]{0,30})(?:\s|$)")   # the gate's own pattern; it logs "-" when none fits


@functools.cache
def holds():
    """(end, seconds, tool, program) of each logged wait, read once per run; a missing log or a damaged line gives none."""
    try:
        with open(HOLDS, encoding="utf-8", errors="replace") as fh:
            return [(int(m[1]), int(m[2]), m[3], m[4]) for m in map(HOLD.fullmatch, map(str.strip, fh)) if m]
    except OSError:
        return []


def queued(c):
    """A8: how much of a slow call was a wait in the start queue, as text; "" when no logged wait fits it."""
    m, start = PROGRAM.match(str(c["input"].get("command", "")).strip()), c.get("sts") or max(c["ts"], c.get("prev") or 0)
    s = max((min(end, c["rts"]) - max(end - n, start) for end, n, tool, word in holds() if tool == c["name"] and word == (m[1] if m else "-")
             and end <= c["rts"] + 1 and min(abs(end - n - c["ts"]), abs(end - n - start)) <= 5), default=0)   # + 1: the log has whole seconds
    return f", {int(s)} s of it in the start queue:" if s >= 1 else ""


# first edit: a shell command that writes a file, by a short list of clear shapes, each at the start of a command (after its runner)
RUN = r"\s*(?:(?:then|do|else|sudo|env|time|rtk(?: bypass)?|timeout\s+\S+|xargs(?:\s+-\S+)*|\w+=\S*)\s+)*"
TOOL = re.compile(RUN + r"(?:sed\s(?:.*\s)?-(?:[nErsuz]*i|-in-place)|perl\s(?:.*\s)?-\w*pi"
                  r"|git(?:\s+-C\s+\S+)?\s+apply\b(?!.*--(?:check|stat|numstat|summary)\b)|patch\s(?!.*--dry-run\b))")
SCRIPT = re.compile(RUN + r"(?:\S*/)?(?:python[\d.]*|node)\s")
MODE = r"""(?:mode\s*=\s*)?\\?["'][rbt]*[wax+][bt+]*\\?["']"""
WRITES = re.compile(r"(?<!stdout)(?<!stderr)\.write\(|\bwrite_text\(|\.open\(\s*" + MODE + r"|\bopen\((?:[^()\n]|\([^()\n]*\))*?,\s*" + MODE)
TARGET = re.compile(r"(?:(?<![\d<>=-])|(?<!\d)1)>>?(?!&)\s*(\S+)|^" + RUN + r"tee(?:\s+-\S+)*\s+([^\s<>-]\S*)")   # not 2>, -> or =>
# no edit: a temp or scratch folder, a path in a variable (unknown place), the saved output of a run
NO_EDIT = re.compile(r"^(?:/private)?/(?:var/)?(?:tmp|dev)(?:/|$)|(?:^|/)[._]?scratch(?:pad)?(?:/|$)|^\$|\.(?:log|out|done)$")   # not a project named scratch-x


def scratch(path, cwd):
    """C6: a file in a temp or scratch folder, unless the session works in that folder: then it is the project."""
    return bool(NO_EDIT.search(path)) and not path.startswith(cwd.rstrip("/") + "/")


def text(c):
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        return " ".join(text(x.get("text") or x.get("content") or "") for x in c if isinstance(x, dict))
    return ""


def aside(cmd):
    """(command without comments, texts put aside, function that puts them back): quoted text and heredocs, a > or a ; in them is only text."""
    from hiccup_more import HEREDOC, QUOTED   # here, not at the top: hiccup_more imports this module
    held = []

    def hold(s):
        held.append(s)
        return f"\0{len(held) - 1}\0"

    def full(s):
        return re.sub("\0(\\d+)\0", lambda m: full(held[int(m[1])]), s)
    cmd = HEREDOC.sub(lambda m: f"{hold(m[0])}{m[3]}\n", cmd.replace("\\\n", " ").replace("\0", ""))
    return re.sub(r"(?<!\S)#[^\n]*", "", QUOTED.sub(lambda m: hold(m[0]), cmd)), held, full


# C2, A13, A17: commands that only look; not one whose exit code is a check (git diff --check), not a test run through rtk
LOOK = re.compile(r"(?!.*\brtk\s+test\s)(?!.*\s--(?:check|exit-code|exit-status)\b)" + RUN + r"(?:(?:cat|head|tail|[ef]?grep|rg|ls|wc|cut|sort|uniq|tr|jq|stat|date|echo|printf|cd|test|\[\[?|true|ps|free"
                  r"|sed\s+-n(?!.*\s-(?:\w*i|-in-place))|git(?:\s+-C\s+\S+|\s+--no-pager)*\s+(?:status|log|diff|show|grep|rev-parse|branch|ls-files)"
                  r"|gh\s+\w+\s+(?:view|list|checks)|agent-cpu-gate\s+status)(?=\s|$)|\w+=\S*\s*$)")
SUB = re.compile(r"\$\(\([^()]*\)\)|\$\(([^()`]*)\)")   # $((sum)) or $(commands)
LOOK_CAP = 4000   # a longer command is not judged: the patterns above can cost quadratic time


def looks(cmd):
    """True when every command in this command line only reads or prints: its exit code is the last grep or git, not a failed check."""
    if len(cmd) > LOOK_CAP:
        return False
    cmd, held, _ = aside(cmd)
    live = [cmd] + [s for s in held if not re.match(r"'|<<-?\s*['\"]", s)]   # the shell runs a $( ) in "..." and in an open heredoc too
    if any(re.search(r"\$\(|`", SUB.sub("", s)) for s in live):
        return False
    parts = [p for p in re.split(r"[;\n()|&]+", re.sub(r"\d*>&\d?|&>", ">", SUB.sub("x", cmd))) if p.strip()]
    return bool(parts) and all(LOOK.match(p) for p in parts) and all(looks(r) for s in live for r in SUB.findall(s) if r.strip())


# the agent says that the next run is meant to fail: a short list of clear words, no negation before them, no end of the red step after them
MEANT = re.compile(r"\b(?:(?:expect(?:ed|ing|s)?(?: (?:it|this|them|these|both|all))?(?: to)?|should|must) (?:(?:now|still|all|both|to) )*(?:fail|(?:go |be )?red)\b"
                   r"(?! (?:if|when|unless|on (?!the old)|for|with an? |closed|loud|open|fast|safe))"   # "must fail when X": what the code does, not this run
                   r"|red (?:run|step|first)\b|fails? first\b|mutants?\b|mutation run\b|on the old code\b)", re.I)
UNMEANT = re.compile(r"n't\b|\b(?:not?|none|nothing|never|neither|nor|without|if|pass(?:es|ed)?|green)\b", re.I)
OVER = re.compile(r"\b(?:green|pass(?:es|ed)?|done|confirmed|killed|fixed|failed)\b", re.I)


def meant(c, msgs):
    """True when the text just before this call (no other call between), or its description, says it is meant to fail."""
    i = next((i for i in range(len(msgs) - 1, -1, -1) if msgs[i]["line"] <= c["line"]), -1)
    if i > 0 and not msgs[i].get("tail") and not msgs[i - 1]["tool"]:
        i -= 1
    said = (msgs[i].get("tail", "") if i >= 0 else "", str(c["input"].get("description", ""))[:500])
    return any(not UNMEANT.search(re.split(r"[.,;:!?\n(]", s[:m.start()])[-1]) and not OVER.search(s, m.end()) for s in said for m in MEANT.finditer(s))


def real(c, msgs):
    """C2, A13: a failure that counts: not one of a command that only looks, not one the agent announced."""
    return not looks(str(c["input"].get("command", ""))) and not meant(c, msgs)


# A17: a shell's own message at the start of a line; a printed exit code (label and value) and the commands whose exit 1 is no failure
NOT_FOUND = re.compile(r"^(?:\S+: (?:eval: )?line \d+|(?:\S*/)?(?:ba|z)?sh(?::\d+)?|\(eval\):\d+): (?:command not found: \S+|\S+: command not found)\.*[ \r]*$", re.M)
PRINTS = re.compile(RUN + r"(?:echo|printf)\s")
CODE = re.compile(r"\b((?:rc|ret|status|exit(?:[ _-]?(?:code|status))?)(?: ?[=:] ?| ))(?:\$\?|\$\{?(?:PIPESTATUS|rc|ret|code|status|st|ec|e|r|s|x)\b|%[ds])", re.I)
QUIET = re.compile(RUN + r"(?:(?:if|!|\{)\s+)*(?:git(?:\s+-C\s+\S+)?\s+(?:diff|grep)|[efz]?grep|rg|diff|cmp)\s")


def hidden(c, body):
    """A17: what shows a failure in the whole result of a call that did not fail: a "command not found", or an exit code the command printed; else ""."""
    if c["name"] != "Bash" or body.startswith("Exit code "):
        return ""
    if m := NOT_FOUND.search(body):
        return m[0].strip()
    cmd = str(c["input"].get("command", ""))
    if "$?" not in cmd and "PIPESTATUS" not in cmd or len(cmd) > LOOK_CAP:
        return ""
    (cmd, _, full), prints, before = aside(cmd), {}, ""   # prints: label -> for each print, whether a grep or diff ran just before it
    for part in re.split(r"[;\n()|&]+", re.sub(r"\d*>&\d?|&>", ">", cmd)):
        if PRINTS.match(part):
            for m in CODE.finditer(full(part)):
                prints.setdefault(m[1], []).append(bool(QUIET.match(before)))
        elif part.strip() and not re.match(r"\s*\w+=\S*\s*$", part):
            before = part
    for label, quiet in prints.items():
        shown = list(re.finditer(r"(?<![\w$-])" + re.escape(label) + r"(\d{1,3})\b", body))
        for i, m in enumerate(shown):
            if int(m[1]) and not (int(m[1]) == 1 and (quiet[i] if len(shown) == len(quiet) else any(quiet))):   # a loop prints more: any
                return m[0]
    return ""


def repo(c):
    """C12: owner/repo of the pull request a call opened: from the address in its result, else from --repo or -R, else ''."""
    m = re.findall(r"://[^\s/]+/(\S+?)/(?:-/)?(?:pulls?|merge_requests)/\d", c["res"]) or re.findall(r"\s(?:--repo|-R)[\s=]+[\"']?([\w./:-]+)", c["cmd"])
    return "/".join(m[-1].split("/")[-2:]).lower() if m else ""


def shell_write(c):
    """True when a shell call that ran writes a file. shortcut: a > b inside [[ ]] or (( )) counts too, tighten when it false-alarms."""
    from hiccup_more import REFUSED
    if c["name"] != "Bash" or c["err"] and (REFUSED.match(c["res"]) or GATE.match(c["res"])):
        return False
    (cmd, _, full), away = aside(str(c["input"].get("command", ""))), False   # away: after a cd to such a folder
    for part in re.split(r"[;\n()|]|&&", cmd):
        if TOOL.match(part) or SCRIPT.match(part) and WRITES.search(full(part)):
            return True
        for m in TARGET.finditer(part):
            path = full(m[1] or m[2]).strip("'\"")
            if not NO_EDIT.search(path) and not (away and path[0:1] not in ("/", "~")):
                return True
        if m := re.match(r"\s*cd\s+(\S+)", part):
            away = bool(NO_EDIT.search(full(m[1]).strip("'\"")))
    return False


def rules(threads, hit, out):
    each = [(c, "main" if i == 0 else th["path"].rsplit("/", 1)[-1], kind) for i, th in enumerate(threads) for kind in ("calls", "unjudged") for c in th[kind]]
    hit(out, "A15", [(c["ts"], c.get("rline") or c["line"], label, c["res"]) for c, label, _ in each if c["err"] and GATE.match(c["res"])])
    hit(out, "A16", [(c["ts"], c["line"], label, c["cmd"] or c["file"] or c["name"]) for c, label, kind in each if kind == "unjudged"])   # whole session
    for i, th in enumerate(threads):
        hit(out, "A17", [(c["ts"], c.get("rline") or c["line"], "main" if i == 0 else th["path"].rsplit("/", 1)[-1], f"{c['hid']} <- {c['cmd'][:80]}")
                         for c in th["calls"] if c.get("hid") and not c["err"] and real(c, th["msgs"])])
