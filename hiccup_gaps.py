"""hiccup_gaps: detections added from the 2026-12-29 retro. Imported by hiccup_more; its TRIGGERS rows join hiccup_rules.TRIGGERS."""
import functools, os, re

TRIGGERS = {"A15": (1, "G", "refused by the CPU gate"), "A16": (2, "G", "calls with no verdict, to send again"),
            "A17": (1, "GP", "failure hidden in a good call"), "A18": (1, "G", "waited to start (60 s+)")}
QUEUE_S = 60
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
    """A8: how much of a slow call was a wait in the start queue, as text; "" unless exactly one logged wait fits: the log names no call."""
    m, start = PROGRAM.match(str(c["input"].get("command", "")).strip()), c.get("sts") or max(c["ts"], c.get("prev") or 0)
    fits = [min(end, c["rts"]) - max(end - n, start) for end, n, tool, word in holds() if tool == c["name"] and word == (m[1] if m else "-")
             and end <= c["rts"] + 1 and min(abs(end - n - c["ts"]), abs(end - n - start)) <= 5]   # + 1: the log has whole seconds
    return f", {int(fits[0])} s of it in the start queue:" if len(fits) == 1 and fits[0] >= 1 else ""


# first edit: a shell command that writes a file, by a short list of clear shapes, each at the start of a command (after its runner)
RUN = r"\s*(?:(?:then|do|else|sudo|env|time|rtk(?: bypass)?|timeout\s+\S+|xargs(?:\s+-\S+)*|\w+=\S*)\s+)*"
TOOL = re.compile(RUN + r"(?:sed\s(?:.*\s)?-(?:[nErsuz]*i|-in-place)|perl\s(?:.*\s)?-\w*pi"
                  r"|git(?:\s+-C\s+\S+)?\s+apply\b(?!.*--(?:check|stat|numstat|summary)\b)|patch\s(?!.*--dry-run\b))")
SCRIPT = re.compile(RUN + r"(?:\S*/)?(?:python[\d.]*|node)\s")
MODE = r"""(?:mode\s*=\s*)?\\?["'][rbt]*[wax+][bt+]*\\?["']"""
WRITES = re.compile(r"(?<!stdout)(?<!stderr)\.write\(|\bwrite_text\(|\.open\(\s*" + MODE + r"|\bopen\((?:[^()\n]|\([^()\n]*\))*?,\s*" + MODE)
TARGET = re.compile(r"(?:(?<![\d<>=-])|(?<!\d)1)>>?(?!&)\s*(\S+)|^" + RUN + r"tee(?:\s+-\S+)*\s+([^\s<>-]\S*)")   # not 2>, -> or =>
# no edit: a temp or scratch folder, a path in a variable (unknown place), the saved output of a run
NO_EDIT = re.compile(r"^(?:/private)?/(?:var/)?(?:tmp|dev)(?:/|$)|(?:^|/)[._]?scratchpad(?:/|$)|^\$|\.(?:log|out|done)$")   # not a project in a folder named scratch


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
    from hiccup_more import HEREDOC, WORDS   # here, not at the top: hiccup_more imports this module
    held = []

    def hold(s):
        held.append(s)
        return f"\0{len(held) - 1}\0"

    def full(s):
        return re.sub("\0(\\d+)\0", lambda m: full(held[int(m[1])]), s)
    cmd = HEREDOC.sub(lambda m: f"{hold(m[0])}{m[3]}\n", cmd.replace("\\\n", " ").replace("\0", ""))
    return WORDS.sub(lambda m: "" if m[0][0] == "#" else m[0] if m[0][0] == "\\" else hold(m[0]), cmd), held, full


# C2, A13, A17: commands that only look; not one whose exit code is a check (git diff --check, gh pr checks), not a test run through rtk
LOOK = re.compile(r"(?!.*\brtk\s+test\s)(?!.*\s--(?:check|exit-code|exit-status)\b)" + RUN + r"(?:(?:cat|head|tail|[ef]?grep|rg|ls|wc|cut|sort|uniq|tr|jq|stat|date|echo|printf|cd|test|\[\[?|true|ps|free"
                  r"|sed\s+-n(?!.*\s-(?:\w*i|-in-place))|git(?:\s+-C\s+\S+|\s+--no-pager)*\s+(?:status|log|diff|show|grep|rev-parse|branch|ls-files)"
                  r"|gh\s+\w+\s+(?:view|list)|agent-cpu-gate\s+status)(?=\s|$)|\w+=\S*\s*$)")
# of these, the ones whose exit code is a check, and the ones that write
ACTS = re.compile(RUN + r"(?:(?:test|\[\[?)\s|jq\s(?:.*\s)?-[a-zA-Z]*e[a-zA-Z]*(?=\s|$)|git\s(?:.*\s)?diff\s(?:.*\s)?--quiet\b|sort\s(?:.*\s)?(?:-[a-zA-Z]*o|--output))|[^>]*>")
SUB = re.compile(r"\$\(\([^()]*\)\)|\$\(([^()`]*)\)")   # $((sum)) or $(commands)
LOOK_CAP = 4000   # a longer command is not judged: the patterns above can cost quadratic time


def looks(cmd):
    """True when every command in this command line only reads or prints: its exit code is the last grep or git, not a failed check."""
    if len(cmd) > LOOK_CAP:
        return False
    cmd, held, _ = aside(cmd)
    if re.search(r"['\"]", re.sub(r"\\.", "", cmd)):   # a quote that never closes: what runs is not known
        return False
    live = [cmd] + [s for s in held if not re.match(r"'|<<-?\s*['\"]", s)]   # the shell runs a $( ) in "..." and in an open heredoc too
    if any(re.search(r"\$\(|`", SUB.sub("", s)) for s in live):
        return False
    parts = [p for p in re.split(r"[;\n()|&]+", re.sub(r"\d*>&[\d-]|(?:&|\d*)>>?\s*/dev/null(?![\w./-])", " ", SUB.sub("x", cmd))) if p.strip()]
    return bool(parts) and all(LOOK.match(p) and not ACTS.match(p) for p in parts) and all(looks(r) for s in live for r in SUB.findall(s) if r.strip())


# the agent says that this run is meant to fail: a short list of whole clauses. Every clause of its last sentence must be on it, so a word of
# the red step in any other sentence (over, denied, planned, what the code does) leaves nothing out: in doubt the run counts
NEW, OLD = r"(?:(?:the|my|these|both|all|two|three|\d+) )*new (?:tests?|cases?)", r"(?: (?:on the old code|before the (?:fix|change)|without the fix))"
GO, RED = r"(?:(?:now|first|ok|so) )*(?:(?:let me|let's|i) )?(?:(?:run|do|start|try) )?(?:(?:with|on|against) )?", r"(?:(?:now|all|both|first) )*(?:fail|(?:(?:go|be|turn) )?red)"
MEANT = re.compile(GO + r"(?:(?:the|a|this|each|one) )?(?:red (?:run|step)|red first|mutation run|mutants?(?: (?:\d+|[a-z]))?)(?: now| first|" + OLD + ")*"
                   r"|(?:(?:(?:i|we) )?(?:now )?expect(?: (?:it|this|them|these|both|all|" + NEW + "))?|expected|expecting)(?: to)? " + RED + "(?: now| first|" + OLD + ")*"
                   "|(?:" + NEW + "|(?:the )?mutants?) (?:should|must|will) " + RED + "(?: now| first|" + OLD + ")*"
                   r"|(?:this|these|they|it|both|all) (?:should|must|will) (?:" + RED + OLD + r"+|(?:(?:now|all|both) )*(?:go|turn) red)|" + GO + NEW + OLD + "+", re.I)
BESIDE = re.compile(r"now|first|ok|so|" + GO + NEW + r"(?: (?:come|go))?(?: first)?", re.I)   # may stand beside one of these

# a description is about its own call, so there an expectation at the end is enough: "Run the suite (expected to fail)"
EXPECTS = re.compile(r"(?!.*(?:n't|\b(?:not?|none|never|nothing|if|when|until|was|were|pass(?:es|ed)?|green)\b))(?:.*[\s(])?(?:expect(?:ed|ing)?(?: (?:it|this|them|these|both|all))?(?: to)?|to (?:see|watch) (?:it|them)|(?<=[,(])\s?(?:should|must)|(?<=, )(?:should|must)) "
                     + RED + "(?: now| first|" + OLD + r")*[\s.)]*", re.I)


def announces(s):
    last = re.split(r"(?<=[.!?])\s+|\n+", re.sub(r"[*`]", "", s).strip())[-1]
    parts = [p for p in (p.strip(" \t.!#>-") for p in re.split(r"[,;:()]|\s[-\u2013\u2014]+\s", last)) if p]
    return any(map(MEANT.fullmatch, parts)) and all(MEANT.fullmatch(p) or BESIDE.fullmatch(p) for p in parts)


def meant(c, msgs):
    """True when the text just before this call (no other call between), or its description, says it is meant to fail."""
    i = next((i for i in range(len(msgs) - 1, -1, -1) if msgs[i]["line"] <= c["line"]), -1)
    if i > 0 and not msgs[i].get("tail") and not msgs[i - 1]["tool"]:
        i -= 1
    return announces(msgs[i].get("tail") or "" if i >= 0 else "") or announces(d := str(c["input"].get("description", ""))[:500]) or bool(EXPECTS.fullmatch(d))


def real(c, msgs):
    """C2, A13: a failure that counts: not one of a command that only looks, not one the agent announced."""
    return not looks(str(c["input"].get("command", ""))) and not meant(c, msgs)


# A17: a shell's own message at the start of a line; a printed exit code (label and value) and the commands whose exit 1 is no failure
NOT_FOUND = re.compile(r"^(?:\S+: (?:eval: )?line \d+|(?:\S*/)?(?:ba|z)?sh(?::\d+)?|\(eval\):\d+): (?:command not found: \S+|\S+: command not found)\.*[ \r]*$", re.M)
PRINTS = re.compile(RUN + r"(?:echo|printf)\s")
CODE = re.compile(r"\b((?:rc|ret|status|exit(?:[ _-]?(?:code|status))?)(?: ?[=:] ?| ))(?:\$\?|\$\{?(?:PIPESTATUS|rc|ret|code|status|st|ec|e|r|s|x)\b|%[ds])", re.I)
QUIET = re.compile(RUN + r"(?:(?:if|!|\{)\s+)*(?:git(?:\s+-C\s+\S+)?\s+(?:diff|grep)|[efz]?grep|rg|diff|cmp)\s")


# A17: a commit or push (a new pull request: PR_OPEN, a merge: releases); names of tests or checks in these are only paths; a step that may depend on the code
SHIP = re.compile(RUN + r"git(?:\s+-[cC]\s+\S+|\s+--\S+)*\s+(?:commit|push)\b")
NO_CHECK = re.compile(RUN + r"(?:git\s(?!.*\s--check\b)|(?:cp|mv|rm|ln|mkdir|touch|chmod)\s)")
DEPENDS = re.compile(RUN + r"(?:(?:if|elif|case|test|exit|return)\b|\[)")
KEEPS = re.compile(r"\s*(\w+)=\S*\s*$")


def steps(cmd):
    """The commands of a command line with its quoted text put aside, each after the first with the separator before it: [a, ";", b, ...]."""
    return re.split(r"([;\n()|&]+)", re.sub(r"\d*>&\d?|&>", ">", cmd))


def checks(cmd):
    """True when this one command is a check: a name in a sentence, or in a command that only looks or copies, is none."""
    from hiccup_more import bare
    from hiccup_rules import CHECK
    cmd = bare(cmd)
    return bool(CHECK.search(cmd) or re.search(r"\baudit\b", cmd)) and not LOOK.match(cmd) and not NO_CHECK.match(cmd)


def ships(step, full):
    from hiccup_more import DRY, PR_OPEN, releases
    return not DRY.search(step) and bool(SHIP.match(step) or PR_OPEN.search(step) or releases(full(step)))


def passed(c, cwd):
    """A17: True when this call commits, pushes, opens or merges a pull request; False when it edits or checks first; None when it does neither."""
    from hiccup_more import REFUSED
    from hiccup_rules import EDIT
    if c["name"] in EDIT:
        return None if c["err"] or scratch(c["file"], cwd) else False
    if c["name"] != "Bash" or c["err"] and (REFUSED.match(c["res"]) or GATE.match(c["res"])):
        return None
    cmd = str(c["input"].get("command", ""))
    if len(cmd) > LOOK_CAP:   # not judged: no finding rests on it
        return False
    cmd, _, full = aside(cmd)
    parts = steps(cmd)
    n = next((i for i in range(0, len(parts), 2) if ships(parts[i], full)), len(parts))
    if any(checks(full(p)) for p in parts[:n:2]) or shell_write({**c, "input": {"command": full("".join(parts[:n]))}}):
        return False
    return True if n < len(parts) else None


def hidden(c, body):
    """A17: (what shows a failure in the whole result of a call that did not fail, whether that alone is a finding), else "".

    A finding alone: "command not found", a printed 126 or 127, a printed code of a check with a commit, push or pull request after it in this
    command. Another printed code of a check counts when a later call passes it over (rules).
    """
    if c["name"] != "Bash" or body.startswith("Exit code "):
        return ""
    if m := NOT_FOUND.search(body):
        return m[0].strip(), True
    cmd = str(c["input"].get("command", ""))
    if "$?" not in cmd and "PIPESTATUS" not in cmd or len(cmd) > LOOK_CAP:
        return ""
    (cmd, _, full), prints, kept, run = aside(cmd), {}, {}, []   # kept: rc=$? -> its pipeline; run: the commands of the last pipeline
    parts = steps(cmd)
    for i in range(0, len(parts), 2):
        part = parts[i]
        if PRINTS.match(part):
            for m in CODE.finditer(s := full(part)):   # prints: label -> for each print: is exit 1 no failure, is it a check, its place
                own = next((kept[v] for v in re.findall(r"\$\{?(\w+)", s[m.start():]) if v in kept), run)
                prints.setdefault(m[1], []).append((bool(own and QUIET.match(own[-1])), any(checks(full(p)) for p in own), i))
        elif m := KEEPS.match(part):
            if re.search(r"\$\?|PIPESTATUS", full(part)):
                kept[m[1]] = run
        elif part.strip():
            run = run + [part] if i and parts[i - 1] in ("|", "|&") else [part]
    later = ""
    for label, ps in prints.items():
        shown = list(re.finditer(r"(?<![\w$-])" + re.escape(label) + r"(\d{1,3})\b", body))
        for i, m in enumerate(shown):
            quiet, check, at = zip(*([ps[i]] if len(shown) == len(ps) else ps))   # a loop prints more: any of them
            if int(m[1]) in (126, 127):
                return m[0], True
            if not int(m[1]) or int(m[1]) == 1 and any(quiet) or not all(check):
                continue
            rest = parts[max(at) + 2::2]
            rest = rest[:next((j for j, p in enumerate(rest) if DEPENDS.match(p)), len(rest))]
            if any(ships(p, full) for p in rest):
                return m[0], True
            if not shell_write({**c, "input": {"command": full("\n".join(rest))}}):
                later = later or (m[0], False)
    return later


def repo(c):
    """C12: owner/repo of the pull request a call opened: from the address in its result, else from --repo or -R, else ''."""
    m = re.findall(r"://[^\s/]+/(\S+?)/(?:-/)?(?:pulls?|merge_requests)/\d", c["res"]) or re.findall(r"\s(?:--repo|-R)[\s=]+[\"']?([\w./:-]+)", c["cmd"])
    return "/".join(m[-1].split("/")[-2:]).lower() if m else ""


def per_repo(calls, asks):
    """C12: the pull requests opened between two owner requests, per repository; one that opened but names none goes with the one before it."""
    from hiccup_more import PR_OPEN
    turns, groups = {}, {}
    for c in calls:
        if PR_OPEN.search(c["cmd"]):
            turns.setdefault(sum(1 for a in asks if a < c["line"]), []).append((repo(c), c))
    for turn, cs in turns.items():
        last = ""   # none before it: apart, it is mostly a try that failed behind a pipe
        for r, c in cs:
            last = r or last
            groups.setdefault((turn, r or ("" if c["err"] else last)), []).append((c["ts"], c["line"], "main", c["cmd"]))
    return groups.values()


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


def held(c, calls):
    """A18: seconds a call waited before its call-started record, however short it ran; 0 without the record or when the owner answered a card (D8).

    No record, so not seen: calls of subagents, agent starts; the gate's own log has them.
    Calls of one message can run one after another: the clock starts at the newest result before the start.
    """
    if not (c["ts"] and c.get("sts")) or c["sts"] - c["ts"] < QUEUE_S or str(c.get("by")).startswith("user"):
        return 0
    return int(c["sts"] - max([c["ts"]] + [d["rts"] for d in calls if d["rts"] and d["rts"] <= c["sts"]]))


def rules(threads, hit, out):
    each = [(c, "main" if i == 0 else th["path"].rsplit("/", 1)[-1], kind) for i, th in enumerate(threads) for kind in ("calls", "unjudged") for c in th[kind]]
    hit(out, "A15", [(c["ts"], c.get("rline") or c["line"], label, c["res"]) for c, label, _ in each if c["err"] and GATE.match(c["res"])])
    hit(out, "A16", [(c["ts"], c["line"], label, c["cmd"] or c["file"] or c["name"]) for c, label, kind in each if kind == "unjudged"])   # whole session
    for i, th in enumerate(threads):
        cs, label = th["calls"], "main" if i == 0 else th["path"].rsplit("/", 1)[-1]
        hit(out, "A18", [(c["ts"], c["line"], label, f"waited {s} s to start: {c['cmd'] or c['file'] or c['name']}") for c in cs if (s := held(c, cs)) >= QUEUE_S])
        over = lambda n: next((p for d in cs[n + 1:] if (p := passed(d, th["cwd"])) is not None), False)
        hit(out, "A17", [(c["ts"], c.get("rline") or c["line"], label, f"{c['hid'][0]} <- {c['cmd'][:80]}")
                         for n, c in enumerate(cs) if c.get("hid") and not c["err"] and real(c, th["msgs"]) and (c["hid"][1] or over(n))])
