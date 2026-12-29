"""hiccup_gaps: detections added from the 2026-12-29 retro. Imported by hiccup_more; its TRIGGERS rows join hiccup_rules.TRIGGERS."""
import re

TRIGGERS = {"A15": (1, "G", "refused by the CPU gate"), "A16": (2, "G", "calls with no verdict, to send again")}
# A15: from the start of the result, after the hook prefix at most: another hook that quotes the text, or a file that holds it, does not count
GATE = re.compile(r"\s*(<\w+>\s*)?(PreToolUse:\S+ hook error: )?CPU gate: (waited \d+ s in the queue|not started, memory is low)")


def rules(threads, hit, out):
    each = [(c, "main" if i == 0 else th["path"].rsplit("/", 1)[-1], kind) for i, th in enumerate(threads) for kind in ("calls", "unjudged") for c in th[kind]]
    hit(out, "A15", [(c["ts"], c.get("rline") or c["line"], label, c["res"]) for c, label, _ in each if c["err"] and GATE.match(c["res"])])
    hit(out, "A16", [(c["ts"], c["line"], label, c["cmd"] or c["file"] or c["name"]) for c, label, kind in each if kind == "unjudged"])   # whole session
