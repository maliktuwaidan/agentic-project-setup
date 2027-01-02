"""hiccup_more: triggers added from the 2026-12-16 hiccup audit, and transcript helpers. Imported by hiccup_rules.

rules() runs after hiccup_rules' own rules on the same threads; its TRIGGERS rows join hiccup_rules.TRIGGERS.
"""
import datetime, glob, hashlib, json, os, re
import hiccup_gaps as hg


def ts(v):
    try:
        return datetime.datetime.fromisoformat(str(v).replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


def session_files(main):
    """Main transcript + its subagent transcripts (<session>/subagents/agent-*.jsonl)."""
    base = main[:-6]
    return [main] + sorted(glob.glob(os.path.join(base, "subagents", "**", "agent-*.jsonl"), recursive=True))


TRIGGERS = {
    "A13": (1, "G", "error text with exit 0"), "A14": (1, "G", "merge chained after checks with ;"), "B3": (1, "G", "startup context over 60k"), "C11": (1, "G", "self-retraction"),
    "C12": (2, "G", "PRs per owner request"), "C13": (3, "G", "review rounds on one PR"), "E4": (2, "G", "agents fail on one first error"),
    "E5": (5, "G", "relay-only turns (3 over 300k)"), "B5": (1, "G", "release sent over 300k context"),
    **hg.TRIGGERS,
}
OWNER_WAIT = re.compile(r"AskUserQuestion|ExitPlanMode|run_in_terminal|start_session")   # A8: the time is the owner's, not a slow command
QUEUED = re.compile(r"waited \d+ s in the queue")                    # A8: the CPU gate held the call before it ran
DENIED = re.compile(r"classifier|auto mode|\bdenied\b", re.I)          # A8: refused by a permission verdict, never ran
# B5: matched at the start of each command, after its runner (sudo, bash, timeout, ...): a script that is only named, or a test script, does not count
RELEASE = re.compile(r"(?:(?:then|do|else|!|nohup|time|exec|env|rtk|sudo(?:\s+-u\s+\S+|\s+-(?!u\b)\w+)*|(?:ba)?sh(?:\s+-(?!\w*n)\w+)*|timeout\s+\S+|[\w./~-]+ run\b(?:(?! --\s)[^\n])* --|\w+=\S*)\s+)*"
                     r"(?:(?!(?:\S*/)?(?:(?:self)?tests?[._-][\w.-]*|[\w.-]*[._-](?:self)?tests?|tests/[\w.-]*)\.sh\b)(\S*/)?(agent-forge pr (land|merge)\b|gh pr merge\b|[\w.-]+\.sh (merge|release|deploy)\b(?!\S*/\S*\.[a-z]|[\w.-]*\btest\.[a-z])|[\w.-]*(deploy|release)[\w-]*\.sh\b"
                     r"|[\w.-]*-ship\.sh\b|[\w.-]*ship\.sh\s+\d)|git\b[^\n]*?\spush\b[^\n]*[\s:+](main|master)(?![\w/.-])|make\b[^\n]*\b(deploy|release)\b)")
DRY = re.compile(r"--help\b|--dry-run\b")
HEREDOC = re.compile(r"<<-?\s*(['\"]?)([\w-]+)\1([^\n]*)\n(?:.*?\n)?\s*\2\b", re.S)   # shortcut: a script sent to ssh or bash on stdin is not read, add when it hides a release
REMOTE = re.compile(r"(\bssh\b[^'\"\n;|&]*|\bsh\s+-\w*c\s+)(['\"])(.*?)\2", re.S)      # ssh host '...', sh -c '...': the quoted text runs
QUOTED = re.compile(r"'([^']*)'|\"((?:\\.|[^\"\\])*)\"", re.S)

WORDS = re.compile(r"\\.|(?<![^\s;|&()])#[^\n]*|" + QUOTED.pattern, re.S)   # one pass: a quote in a comment opens nothing, nor does \' or a # in quotes


def bare(cmd):
    """A command line without heredocs, comments and quoted sentences; a quoted word, and the text that ssh or sh -c runs, stay."""
    cmd = HEREDOC.sub(r" \3\n", cmd.replace("\\\n", " "))
    return WORDS.sub(lambda q: "" if q[0][0] == "#" else q[0] if q[0][0] == "\\" else "x" if re.search(r"[\s;&|()]", q[1] or q[2] or "") else q[1] or q[2] or "", REMOTE.sub(r"\1\n\3\n", cmd))


def releases(cmd):
    """B5: true when one command in this command line runs a merge, deploy, release or ship step."""
    return any(RELEASE.match(s.strip()) and not DRY.search(s) for s in re.split(r"[;&|\n(]|\{\s|(?<!\S)#[^\n]*", bare(cmd)))


def res_hash(content, body):
    """A3: hash of a result; an image has no text, so its content counts: the same path with a new image is a new result."""
    if isinstance(content, list) and any(isinstance(b, dict) and b.get("type") == "image" for b in content):
        body = json.dumps(content, sort_keys=True)
    return hashlib.sha1(body.encode(errors="replace")).hexdigest()[:12]


def ran(c):
    """A8: seconds the command itself ran: from its call-started record; without one, 0 for a denial or a queue hold.

    Without the record, calls of one message count as run one after another: the clock starts at the result before this one ("prev") when that is later.
    """
    # shortcut: of calls that ran side by side without the record only the time after the result before counts, drop "prev" when every call has one
    if not (c["ts"] and c["rts"]) or not c.get("sts") and (QUEUED.search(c["res"]) or c["err"] and DENIED.search(c["res"])):
        return 0
    return max(0, c["rts"] - (c.get("sts") or max(c["ts"], c.get("prev") or 0)))


def asked(c, asks):
    """A8: a permission prompt came while the call ran (after its call-started record, if any): D8 counts that wait."""
    # shortcut: a prompt names no call, so a slow call beside another call's prompt is left out too; match them when it does
    return any((c.get("sts") or c["ts"]) <= t <= c["rts"] for t in asks)


def slow(c, limit, asks):
    """A8: the command itself ran limit seconds or more; a wait for an agent, for the owner or a permission, and the prescribed wait call do not count."""
    return ran(c) >= limit and c["name"] not in ("Agent", "Task", "Workflow") and not OWNER_WAIT.search(c["name"]) and not WAIT.match(c["cmd"]) and not asked(c, asks)


def in_a1(e, threads, out):
    """A PermissionDenied hook event of a call that A1 already counts, or that got no verdict: no finding of its own.

    An event from before the call id was recorded: only when every failed call of its tool within 5 s is such a call.
    """
    a1, tid = {f["evidence"][0]["file"] for f in out if f["id"] == "A1" and f["evidence"]}, e.get("tool_use_id")
    own = [kind == "unjudged" or ("main" if i == 0 else os.path.basename(th["path"])) in a1
           for i, th in enumerate(threads) for kind in ("unjudged", "calls") for c in th[kind]
           if c["err"] and (c["id"] == tid if tid else c["name"] == e.get("tool_name") and c["rts"] and abs(c["rts"] - e.get("ts", 0)) < 5)]
    return bool(own) and all(own)


START_CAP, RELAY_CTX, RELAY_BIG, SHIP_CTX = 60_000, 300_000, 3, 300_000
WAIT = re.compile(r"\s*timeout (\d{1,2}|1[0-7]\d)s? (ba)?sh -c (['\"])\s*until\b.*\bdone\s*\3\s*$")   # A8: the prescribed wait call alone, not a slow command
RELAY = re.compile(r"<(side-sessions-event|cross-session-message)\b")   # E5: a session note or a message from another session
SYSMSG = re.compile(r"^\s*<(task-notification|side-sessions-event|ci-monitor-event|cross-session-message)\b")
ERRTXT = re.compile(r"(?m)^\s*(error\b|fatal\b|FAIL(ED)?\b|Traceback \(most recent call last\)|\S+: command not found)", re.I)
CHECKS, MERGE, LOOSE = re.compile(r"\bpr checks\b|--watch\b"), re.compile(r"\bpr (merge|land)\b"), re.compile(r";|\n|\|\|")
# A14: shortcut: a ; inside quotes between the two also counts, tighten when it false-alarms
def merge_after_wait(cmd):
    w = CHECKS.search(cmd)
    g = MERGE.search(cmd, w.end()) if w else None
    return bool(g and LOOSE.search(cmd[w.end():g.start()]))


MASKED = re.compile(r"\|\s*(tail|head)\b|\b(for|while)\b[^;]*;\s*do\b")   # the exit code is the last command's
SEARCH = re.compile(r"\b(grep|rg|ugrep|jq|cat|sed|awk|less)\b")             # reads or searches error text on purpose
RETRACT = re.compile(r"\bcorrection:|\b(I was wrong|I made a mistake|I misread|I need to correct|my (earlier|previous|last) "
                     r"(claim|answer|statement|reply|message) was (wrong|incorrect|false))\b", re.I)
PR_OPEN = re.compile(r"\b(pr|mr)(\.sh)? (create|open)\b")
PR_NUM = re.compile(r"(?:\bPR|\bMR|pull request|#)\s*#?(\d+)", re.I)


def uuids(path):
    """Record uuids of a transcript (the parent of a fork); empty when it is gone."""
    out = set()
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                try:
                    out.add(json.loads(line).get("uuid"))
                except ValueError:
                    pass
    except OSError:
        pass
    return out - {None}


def first_error(th):
    """First failed call's first line with a letter in it, not the 'Exit code N' header; '' when none."""
    c = next((c for c in th["calls"] if c["err"]), None)
    lines = [x.strip() for x in (c["res"] if c else "").splitlines() if x.strip() and not re.fullmatch(r"Exit code \d+", x.strip())]
    return (c, lines[0][:80]) if lines and re.search("[A-Za-z]", lines[0]) else (None, "")


GUARD = re.compile(r"\b(self-?test|probe|(secret|wait|cpu)-(guard|gate)|context-nudge)\b", re.I)
BUG = re.compile(r"\b(does ?n[o']t work|not working)\b", re.I)


def guard_test(c, prompts):
    """A denial the agent asked for: the command, or the request before it, is about testing a guard."""
    ask = next((p["text"] for p in reversed(prompts) if p["line"] < c["line"]), "")
    return bool(GUARD.search(c["cmd"]) or re.search(r"\bguard\b", ask, re.I) and re.search(r"\b(test|probe|deny|denied|selftest)\b", ask, re.I))


WRAP = re.compile(r"(?s)<system-reminder>.*?</system-reminder>|<(cross-session-message|user-prompt-submit-hook|side-sessions-event)\b.*?</\1>|^\s*Stop hook feedback:.*")
def typed(text):
    """What the owner typed: the text without app and hook wrappers; empty when nothing was typed."""
    return WRAP.sub("", text[:20000]).strip()   # capped: many unclosed tags cost quadratic time


def bug_report(p, calls, edit):
    """"X does not work" with nothing edited before it is the task, not a correction."""
    return bool(BUG.search(p["text"])) and not any(c["name"] in edit and c["line"] < p["line"] for c in calls)


REFUSED = re.compile(r"\s*(<\w+>\s*)?PreToolUse:")   # C1 C2 C3 C5 C6: a hook refused the call, its command never ran


# L5: the auto mode could not judge the call, so it never ran: no error, no check, no edit
UNJUDGED = re.compile(r"\s*(<\w+>\s*)?The server-side auto mode classifier gave no verdict\b")
FAILED = re.compile(r"(?s)\s*<task-notification>(?:(?!<summary>|<result>).)*?<status>failed</status>\s*(?:<summary>(.*?)</summary>)?")   # L4


def split(calls):
    no = [c for c in calls if c["err"] and UNJUDGED.match(c["res"])]
    return {"calls": [c for c in calls if c not in no], "unjudged": no}


def failed_runs(th, label):
    """C2: background runs the app reported as failed; a typed message that quotes a notice has no such origin."""
    return [(p["ts"], p["line"], label, m[1] or "background run failed") for p in th["prompts"]
            if p.get("origin") == "task-notification" and (m := FAILED.match(p["text"]))]


def merged(spans):
    """Overlapping (start, end) spans joined, so that shared time counts once."""
    out = []
    for a, b in sorted(spans):
        if out and a <= out[-1][1]:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def waits(live, threads):
    """D8: one event per owner notice, and the spans of the calls that waited on a permission card."""
    m, ev, spans = threads[0], [], []
    stamps = sorted(x["ts"] for x in m["msgs"] + m["prompts"] if x["ts"])
    calls = [c for th in threads for c in th["calls"] if c["ts"] and c["rts"]]
    for e in live:
        t, kind = e.get("ts"), e.get("notification_type")
        if e.get("hook_event_name") != "Notification" or kind not in ("permission_prompt", "idle_prompt") or not t:
            continue
        a, b, tool = t, next((s for s in stamps if s > t), t), ""
        on = [c for c in calls if c["ts"] <= t <= (c.get("sts") or c["rts"])] if kind == "permission_prompt" else []   # began before the notice: it ran, it did not wait
        if on:   # a notice names no call; the app sends it about 6 s after the card opens
            near = min(abs(t - c["ts"] - 6) for c in on) + 0.5   # calls of one message are this close: the first to end waited
            c = min((c for c in on if abs(t - c["ts"] - 6) <= near), key=lambda c: c.get("sts") or c["rts"])
            a, b, tool = c["ts"], c.get("sts") or c["rts"], " " + c["name"]   # call-started: the card was answered, the command runs
            spans.append((a, b))
        ev.append((t, 0, "hook", f"{kind} {int(b - a)} s{tool}"))
    return ev, spans


def blocked(th, at):
    """A11, E4: from each refusal or failure to the end of the next good call of this thread, or to its last record."""
    calls, out = [c for c in th["calls"] if c["ts"] and c["rts"]], []
    last = max([x["ts"] for x in th["msgs"] + th["prompts"] if x["ts"]] + [c["rts"] for c in calls] + at)
    for t in at:
        t = max((c["rts"] for c in calls if c["ts"] == t and c["err"]), default=t)
        out.append((t, next((c["rts"] for c in calls if c["ts"] >= t and not c["err"]), last)))
    return merged(out)


def costs(threads, out, cards, idle):
    """Tokens and seconds of each finding, in its own thread: first to last event, but A11 per refusal, E4 per agent's failure and D8 the time its cards were open."""
    own = {os.path.basename(th["path"]): th for th in threads[1:]}
    for f in out:
        by, tokens, secs = {}, 0, 0   # thread -> its events; a hook event names no thread: main; E1 has no times, so no cost
        for t, label in f.pop("at", [(t, "hook") for t in (f["t0"], f["t1"]) if t]):
            by.setdefault(label if label in own else "main", []).append(t)
        for label, at in by.items():
            th = own.get(label, threads[0])
            spans = blocked(th, at) if f["id"] in ("A11", "E4") else merged(cards) if f["id"] == "D8" and cards else [(min(at), max(at))]
            st = sorted({x["ts"] for x in th["msgs"] + th["prompts"] + th["calls"] if x["ts"]} | {c["rts"] for c in th["calls"] if c["rts"]} | set(at))
            tokens += sum(x["ctx"] for x in th["msgs"] if x["ts"] and any(a <= x["ts"] <= b for a, b in spans))
            secs += sum(y - x for x, y in zip(st, st[1:])   # active time only: an idle gap (night, owner away) is not cost
                        if y - x <= idle and any(a <= x and y <= b for a, b in spans))
        if f["id"] == "D8" and cards:
            secs = sum(b - a for a, b in merged(cards))   # the owner's wait is the cost here, however long
        f["tokens"], f["seconds"] = tokens, int(secs)


def overlaps(threads, edit):
    """(file, agents) where two agents' first-to-last edits of one file overlap in time."""
    own = {}
    for th in threads[1:]:
        for c in th["calls"]:
            if c["name"] in edit and c["file"] and c["ts"]:
                own.setdefault(c["file"], {}).setdefault(os.path.basename(th["path"]), []).append(c["ts"])
    for f, by in own.items():
        v = sorted((min(t), max(t), a) for a, t in by.items())
        if any(y[0] <= x[1] for x, y in zip(v, v[1:])):
            yield f, sorted(by)


def rules(threads, hit, out):
    hg.rules(threads, hit, out)
    m = threads[0]
    for i, th in enumerate(threads):
        label = "main" if i == 0 else os.path.basename(th["path"])
        hit(out, "A13", [(c["ts"], c["line"], label, f"{c['cmd'][:60]} -> {c['res']}") for c in th["calls"] if c["name"] == "Bash"
                         and not c["err"] and MASKED.search(c["cmd"]) and not SEARCH.search(c["cmd"]) and ERRTXT.search(c["res"]) and hg.real(c, th["msgs"])])
        hit(out, "A14", [(c["ts"], c["line"], label, c["cmd"][:90]) for c in th["calls"] if c["name"] == "Bash"
                         and merge_after_wait(str(c["input"].get("command", "")))])   # raw: "cmd" has its newlines folded
        hit(out, "C11", [(x["ts"], x.get("tline", x["line"]), label, x["text"]) for x in th["msgs"] if RETRACT.search(x.get("text", ""))])
    s = next((x for x in m["msgs"] if x["ctx"]), None)
    if s and s["ctx"] > START_CAP:
        hit(out, "B3", [(s["ts"], s["line"], "main", f"context {s['ctx']} at the first reply")])
    ctx = lambda c: next((x["ctx"] for x in reversed(m["msgs"]) if x["line"] <= c["line"]), 0)   # the message that holds the call
    hit(out, "B5", [(c["ts"], c["line"], "main", f"context {ctx(c)}: {c['cmd'][:70]}") for c in m["calls"] if c["name"] == "Bash"
                    and ctx(c) > SHIP_CTX and releases(str(c["input"].get("command", "")))])
    relay, ends = [], [p["line"] for p in m["prompts"][1:]] + [float("inf")]
    for p, end in zip(m["prompts"], ends):   # E5: the turn's only input is another session's note, its output is text only
        turn = [x for x in m["msgs"] if p["line"] < x["line"] < end]
        if turn and RELAY.search(p["text"]) and not typed(p["text"]) and not any(x["tool"] for x in turn):
            ctx = max(x["ctx"] for x in turn)
            relay.append((ctx, (p["ts"], p["line"], "main", f"context {ctx}: {turn[-1].get('text', '')[:60]}")))
    n = len(out)
    hit(out, "E5", [e for _, e in relay])
    if len(out) == n:   # under the threshold: 3 such turns over 300k cost as much
        hit(out, "E5", [e for ctx, e in relay if ctx > RELAY_CTX], "over 300k", RELAY_BIG)
    asks = [p["line"] for p in m["prompts"] if not SYSMSG.search(p["text"]) and "[Request interrupted" not in p["text"]]
    for v in hg.per_repo(m["calls"], asks):
        hit(out, "C12", v)
    rounds = {}
    for c in m["calls"]:   # review agents or skills that name a PR number
        inp = c["input"]
        kind = " ".join(str(inp.get(k, "")) for k in ("subagent_type", "description", "skill"))
        n = PR_NUM.search(f"{kind} {inp.get('prompt', '')} {inp.get('args', '')}")
        if c["name"] in ("Agent", "Task", "Skill") and re.search("review", kind, re.I) and n:
            rounds.setdefault(n.group(1), []).append((c["ts"], c["line"], "main", f"PR {n.group(1)}"))
    for v in rounds.values():
        hit(out, "C13", v)
    same = {}
    for th in threads[1:]:
        c, key = first_error(th)
        if key:
            same.setdefault(key, []).append((c["ts"], c["line"], os.path.basename(th["path"]), key))
    for v in same.values():
        hit(out, "E4", v)
