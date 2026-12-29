"""hiccup_gaps: detections added from the 2026-12-29 retro. Imported by hiccup_more; its TRIGGERS rows join hiccup_rules.TRIGGERS."""
import re

TRIGGERS = {"A15": (1, "G", "refused by the CPU gate"), "A16": (2, "G", "calls with no verdict, to send again")}
# A15: from the start of the result, after the hook prefix at most: another hook that quotes the text, or a file that holds it, does not count
GATE = re.compile(r"\s*(<\w+>\s*)?(PreToolUse:\S+ hook error: )?CPU gate: (waited \d+ s in the queue|not started, memory is low)")

# first edit: a shell command that writes a file, by a short list of clear shapes, each at the start of a command (after its runner)
RUN = r"\s*(?:(?:then|do|else|sudo|env|time|rtk(?: bypass)?|timeout\s+\S+|xargs(?:\s+-\S+)*|\w+=\S*)\s+)*"
TOOL = re.compile(RUN + r"(?:sed\s(?:.*\s)?-(?:[nErsuz]*i|-in-place)|perl\s(?:.*\s)?-\w*pi"
                  r"|git(?:\s+-C\s+\S+)?\s+apply\b(?!.*--(?:check|stat|numstat|summary)\b)|patch\s(?!.*--dry-run\b))")
SCRIPT = re.compile(RUN + r"(?:\S*/)?(?:python[\d.]*|node)\s")
MODE = r"""(?:mode\s*=\s*)?\\?["'][rbt]*[wax+][bt+]*\\?["']"""
WRITES = re.compile(r"(?<!stdout)(?<!stderr)\.write\(|\bwrite_text\(|\.open\(\s*" + MODE + r"|\bopen\((?:[^()\n]|\([^()\n]*\))*?,\s*" + MODE)
TARGET = re.compile(r"(?:(?<![\d<>=-])|(?<!\d)1)>>?(?!&)\s*(\S+)|^" + RUN + r"tee(?:\s+-\S+)*\s+([^\s<>-]\S*)")   # not 2>, -> or =>
# no edit: a temp or scratch folder, a path in a variable (unknown place), the saved output of a run
NO_EDIT = re.compile(r"^(?:/private)?/(?:var/)?(?:tmp|dev)(?:/|$)|(?:^|/)[\w.-]*scratch[\w-]*(?:/|$)|^\$|\.(?:log|out|done)$")


def shell_write(c):
    """True when a shell call that ran writes a file. shortcut: a > b inside [[ ]] or (( )) counts too, tighten when it false-alarms."""
    from hiccup_more import HEREDOC, QUOTED, REFUSED   # here, not at the top: hiccup_more imports this module
    if c["name"] != "Bash" or c["err"] and (REFUSED.match(c["res"]) or GATE.match(c["res"])):
        return False
    held = []   # quoted text and heredocs, put aside: a > or a sed -i in them is only text

    def hold(s):
        held.append(s)
        return f"\0{len(held) - 1}\0"

    def full(s):
        return re.sub("\0(\\d+)\0", lambda m: full(held[int(m[1])]), s)
    cmd = HEREDOC.sub(lambda m: f"{hold(m[0])}{m[3]}\n", str(c["input"].get("command", "")).replace("\\\n", " ").replace("\0", ""))
    cmd, away = re.sub(r"(?<!\S)#[^\n]*", "", QUOTED.sub(lambda m: hold(m[0]), cmd)), False   # away: after a cd to such a folder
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
