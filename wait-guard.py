#!/usr/bin/env python3
"""agent-wait-guard: PreToolUse hook on Bash, three checks. AGENT_WAIT_GUARD=0 turns them off.
By text (main session and subagents, both modes): denies pgrep -f in a loop that sleeps (it finds its own shell), and pkill -f, killall and
a kill of what pgrep -f found (it may be a process of another session): next to a pgrep -f, a kill passes only with a number, $!, $$, %1,
$(cat file) or a variable that holds nothing else. pkill and pgrep limited by an id (-P, -g, -s, -F) pass. A command that the checks
cannot finish in time is refused.
Wait (foreground calls of the main session): denies an until/while loop that sleeps and polls a file or output (grep, rg, [ -e|-f|-s ]),
any loop with a sleep of 10 s or more, any sleep of 60 s or more, and a tail that waits (--pid, -f, -F, --follow, --retry) unless it is
detached or under a timeout below 60 s. Short retries pass. The main session ends its turn instead; the completion notice wakes it.
Masked exit code (background calls, main session and subagents): denies a command that echoes $? and does not restore it, or whose last
pipeline (a `date` after it does not count) has a filter (tee, tail, head, cut, sed, ...) and after it only filters and grep, without
pipefail: its notice says "exit code 0" whatever failed.
A plain read (cat, git log, docker ps, ...) into a filter passes. `echo $? > file` passes: the file keeps the code. Not when it is
appended to the log of the command right before it and only reads (tail, cat, grep, ...) follow: their code is the notice.
The refusal carries the same command in a form that keeps the code, when safe() is sure of one.
A subagent (agent_id set) may wait: it waits on a marker file, not on the notice. A missing agent_id is
read as the main session; if a client ever sets agent_id there, the wait check just allows (fails open)."""
import bisect
import json
import os
import re
import signal
import sys

POLL = re.compile(r"\b(?:grep|rg)\b|\[\s*-[efs]\s|\btest\s+-[efs]\s")
HERE = re.compile(r"(?<!<)<<-?[ \t]*(['\"]?|\\)([\w-]+)(?:\1|(?<=\w))")
QUOTED = re.compile(r"\\.|'[^']*'|\"(?:\\.|[^\"\\])*\"|(?<!\S)#[^\n]*", re.S)
SUBST = re.compile(r"\$\([^()]*\)")
SLEEP = re.compile(r"(?:^|[;&|(\n{]|\bdo\b|\bthen\b|\belse\b)\s*(?:rtk\s+)?sleep\s+(\d+(?:\.\d+)?)([smh]?)\b(?!\s*&(?!&))")
LOOP_S, SLEEP_S, MAX_FORM = 10, 60, 1500
CHECK_S, FORM_S = 2, 1   # CPU seconds for the checks and for safe(), not the clock: a busy server changes nothing; the hook may run 10 s
GAP = re.compile(r"\n\s+")   # blank lines and indent: thousands of them take seconds in the patterns below
CODE = re.compile(r"\$\?(?=([\w\[])?)")
START = r"(?:^|[;|({\n]|(?<!&)&|\b(?:do|then|else)\b)\s*"   # where a command starts, except after &&: that one runs on success only
ECHO = re.compile(START + r"(?:echo|printf)\b(?:[^\n;&|]*(\$(?:\?|\{?PIPESTATUS))(?![^\n;&|)]*?(?<!2)>\s*(?!/dev/)[^&>\s])|[^\n;&|]*)")   # group 1: not when it
# goes to a file. Here and in LOGGED the last branch uses up a statement without a match: no second try from each echo in it
ERREXIT = re.compile(START + r"set\s+-\w*e")
RESTORE = re.compile(r"(?:^|[;&|({\n]|\b(?:do|then|else)\b)\s*(?:(?:exit|return)\s+(?!0\b|\"?\$\?)[\"$\w]|(?:\[|\(\(|test\s|false\b)[^\n;|]*$)")
LOGGED = re.compile(START + r"(?:echo|printf)\b(?:[^\n;&|]*\$(?:\?|\{?PIPESTATUS)[^\n;&|]*>>\s*([^\s;&|)'\"]+)[^\n;&|]*|[^\n;&|]*)")   # the code goes at the end of a file
TARGET = re.compile(r"(>\s*)(['\"])([^\s'\"`()]+)\2")   # a quoted file name after a redirect
SPLIT = re.compile(r";|\n|&&|\|\||(?<![>|])&(?!>)")
PIPE = re.compile(r"(?<!>)\|&?")
FILTER = re.compile(r"\s*(?:rtk\s+)?(?:tee|tail|head|cut|sed|sort|tr|uniq|cat|wc)\b")   # grep alone passes: its code is an answer
GREP = re.compile(r"\s*(?:rtk\s+)?grep\b")
DATE = re.compile(r"\s*date(?:\s|$)")
OPTS = r"(?:\s+-[^\s=]+=\S+|\s+-[^\s=]+\s+[^\s-]\S*)*\s+"   # options before a subcommand: --a=b, -n x
TIMEOUT = r"timeout(?:\s+-(?:[ks]|-signal|-kill-after)\s+\S+|\s+-(?!(?:[ks]|-signal|-kill-after)\s)\S+)*\s+"
PRE = (r"(?:[({]\s*|(?:\w+=(?:\s''\s|\"[^\"]*\"|[^\s\"'])*|rtk(?:\s+bypass)?|sudo(?:\s+-u\s+\S+|\s+-(?!u\b)\w+)*"
       r"|" + TIMEOUT + r"\d\S*)\s+)*")   # VAR=x, sudo, timeout N, rtk or ( before a command
TAIL = re.compile(r"\s*(?:(?:do|then|else|elif|if|while|until|!)\s+)*(" + PRE + r")(?:/\S*/)?tail\s(.*)", re.S)
FOLLOW = re.compile(r"\s-(?:-(?:pid|follow|retry)\b|[\dcnqsvz+]*[fF])")   # -f, -F, -fn5, -n5f, --pid=N, --pid N
LIMIT = re.compile(r"\b" + TIMEOUT + r"(\d+(?:\.\d+)?)([smhd]?)")
CLOSE = re.compile(r"\s*(?:done\b|[)}])")
NESTED = re.compile(r"`[^`]*`?|[$<>]\((?:[^()]|\([^()]*\))*\)?")   # $(...), `...` and <(...), also without the end
# safe() offers a form only for a command made of these parts, after its simple quoted strings became %%%: no grammar, no guess
SIMPLE = re.compile(r"'[^']*'|\"(?:[^\"`\\$]|\\.|\$\{\w+\}|\$(?![({\[$]))*\"", re.S)
PROSE = re.compile(r"'[\w \t.,:=/@%+^~*?\[\]-]*'|\"(?:[\w \t.,:=/@%+^~*?\[\]-]|\$\w|\$\{\w+\})*\"")   # quoted text that cannot hide a code
PLAIN = re.compile(r"&&(?![ \t]*\n)|\|(?!\||[ \t]*\n)|\$(?:\w|\?|\{\w+\})|\d?>>?(?:&\d)?|&>>?|<(?![<>(&])|[\w./:=,+@%^~*?\[\] \t\n;-]")
WORD = re.compile(r"\s*(?:\w+=[^\s<>]*(?:\s+|$))*(?!\d+[<>])([\w.+-]+(?=[\s<>&]|$)|[^\s<>&=]*/[^\s<>]*|$)")   # the command name; "": assignments
SHELL = set(". alias bg break builtin case command continue coproc do done elif else enable esac eval exec exit fg fi for function if in "
            "return select set shopt source then time trap until while".split())   # words that change how the rest runs
NAMES = re.compile(r"\$\{?(?:rc|_)\b|\$\{\?|\b(?:IFS|PIPESTATUS|SHELLOPTS)\b")   # these read differently in the form
LEAD = re.compile(r"\A\s*set -o pipefail[ \t]*(?:;|\n|&&)")
SAY = re.compile(r"[ \t]*((?:echo|printf)[ \t][^&|<>]*(?:>&2)?)\s*")
IDLE = re.compile(r"\s*(?:cd|chmod|cp|declare|export|false|kill|let|ln|local|mkdir|mv|read|readonly|rm|set|sleep|test|touch|true|typeset|unset|wait)\b")
# filters that read to the end and do not fail on a good run
WHOLE = re.compile(r"\s*(?:rtk\s+)?(?:tail(?:\s+(?:-|-n\s*[-+]?)\d+)?|tee(?:\s+-a)?\s+[^\s<>&-][^\s<>&]*|sort(?:\s+-[nru]+)?|uniq(?:\s+-c)?|wc(?:\s+-l)?|cat)"
                   r"(?:\s*(?:(?:(?<=\s)\d)?>>?|&>>?)\s*(?:&\d|[^\s<>&]+))*\s*")   # a digit glued to a word is part of it, as in the shell
RISKY = re.compile(r"\b(?:\w*grep|rg|diff|cmp)\b")   # a code that is an answer: pipefail would report it as a failure
READER = re.compile(   # no code worth keeping
    r"\s*" + PRE + r"(?:(?:[bxz]?zcat|awk|cat|curl|cut|date|df|diff|dmesg|du|echo|find|free|grep|head|journalctl|jq|ls|printenv|printf|ps|rg|sha256sum|sed|sort|ss|stat|tail|tr|uname|uniq|wc|zgrep)\b"
    r"|env\s*(?:\||$)|git(?:\s+-[Cc]\s+\S+|\s+--no-pager)*\s+(?:(?:blame|describe|diff|grep|log|ls-files|ls-remote|ls-tree|reflog|rev-list|rev-parse|shortlog|show|status)\b"
    r"|(?:branch|tag)\b(?![^|]*\s-[dDmMcCf]\b)|(?:stash|worktree)\s+list\b)|gh\s+\w+\s+(?:list|view)\b"
    r"|docker(?:\s+compose)?" + OPTS + r"(?:images|inspect|logs|port|ps|stats|top)\b|kubectl" + OPTS + r"(?:describe|get|logs|top)\b"
    r"|systemctl(?:\s+-\S+)*\s+(?:cat|list-\w+|show|status)\b)")
WAIT = ("Main session: do not wait in the foreground (a loop that sleeps, a long sleep, `tail --pid`, `tail -f`). Send the same command "
        "with run_in_background and end the turn with one line: the completion notice wakes you (token-cost section 3). A `tail -f` "
        "never ends by itself: put `timeout N` before it or add `--pid=N`. AGENT_WAIT_GUARD=0 turns this off.")
MASK = ("This background command hides its exit code, so a failure is reported as \"exit code 0\". Use `set -o pipefail; <cmd> 2>&1 | tee <file>` "
        "(not with head) or `<cmd> > <file> 2>&1`, nothing after it, or `<cmd> > <file> 2>&1; rc=$?; tail <file>; exit $rc`. AGENT_WAIT_GUARD=0 turns this off.")
LONG = "This command is too long to check: put it in a script file and run that. AGENT_WAIT_GUARD=0 turns this off."


def nodoc(cmd):
    """The command without its heredocs (the rest of a first line stays). One pass over the lines: a single pattern for start, body and
    end took 10 s on thousands of starts, longer than the hook may run."""
    ends, out, at, pos = {}, [], 0, 0
    for m in re.finditer(r"\n[ \t]*([\w-]+)", cmd) if "<<" in cmd else ():
        ends.setdefault(m[1], []).append(m.span())
    while ends:
        m = HERE.search(cmd, pos)
        line = cmd.find("\n", m.end()) if m else -1
        if line < 0:
            break
        pos, spans = m.end(), ends.get(m[2], ())
        i = bisect.bisect_left(spans, (line, 0))
        if i < len(spans):
            out += [cmd[at:m.start()], " ", cmd[pos:line]]
            at = pos = spans[i][1]
    return "".join(out) + cmd[at:]


def bare(cmd):
    """The command without heredoc bodies, comments and quoted text, which only mention things; a double-quoted string keeps its variables."""
    return GAP.sub("\n", QUOTED.sub(lambda m: '"%s"' % " ".join(re.findall(r"(?<!\\)\$(?:\?|\{?\w+)", m[0])) if m[0][0] == '"' else " '' " if m[0][0] == "'" else " ", nodoc(cmd)))


def longest(text):
    """Seconds of the longest foreground sleep in this text; 0 when there is none."""
    return max((float(n) * {"m": 60, "h": 3600}.get(u, 1) for n, u in SLEEP.findall(text)), default=0)


def follows(cmd):
    """A tail that waits (--pid, -f, -F, --follow, --retry), not detached with & and not under a short timeout; cmd is bare()."""
    cut = [m.span() for m in SPLIT.finditer(cmd)] + [(len(cmd), len(cmd))]
    parts = [(cmd[a:b], cmd[b:c]) for a, (b, c) in zip([0] + [c for _, c in cut], cut)]
    detached = max((i for i, (part, sep) in enumerate(parts) if sep == "&" and CLOSE.match(part)), default=-1)   # ( ... ) &, done &
    for i, (part, sep) in enumerate(parts):
        for m in map(TAIL.match, PIPE.split(part)) if sep != "&" and i > detached else ():
            if m and FOLLOW.search(" " + NESTED.sub("x", m[2]).split("-- ")[0]):   # tail -5 $(ls -F d): not its own option
                t = LIMIT.search(m[1])
                if not t or not 0 < float(t[1]) * {"m": 60, "h": 3600, "d": 86400}.get(t[2], 1) < SLEEP_S:
                    return True
    return False


def loops(cmd, words):
    """The condition and the body of each loop that starts with one of these words, in one pass: a single pattern starts again at every word."""
    start = body = None
    for m in re.finditer(r"\b(?:" + words + r")\b|[;\n]\s*do\b|\bdone\b", cmd):
        if m[0] == "done":
            if body:
                yield cmd[start:end], cmd[body:m.start()]
                start = body = None
        elif m[0][0] not in ";\n":
            start = start or m.end()
        elif start and not body:
            end, body = m.span()


def waits(cmd):
    cmd = nodoc(GAP.sub("\n", cmd))
    if any("sleep" in a + b and POLL.search(a) for a, b in loops(cmd, "until|while")):
        return True
    cmd = bare(cmd)
    return longest(cmd) >= SLEEP_S or any(longest(";" + b) >= LOOP_S for _, b in loops(cmd, "for|until|while")) or follows(cmd)


def safe(cmd):
    """The refusal text with this command in a form that keeps its exit code; "" unless the whole command has the small allowed shape: a lost
    form costs a line of help, a wrong one is a defect. Text, not updatedInput: when two hooks of a call rewrite it only one wins, and the
    output filter (rtk) rewrites most calls, so the masked command could still run."""
    if len(cmd) > MAX_FORM:
        return ""
    flat = SIMPLE.sub(lambda m: "%" * len(m[0]), cmd)   # same length: a position in it is a position in cmd
    names = [WORD.match(s) for p in stages(LEAD.sub("", flat, count=1)) for s in p]
    if PLAIN.sub("", flat) or NAMES.search(cmd) or not all(n and n[1] not in SHELL for n in names):
        return ""
    start, m, last, core, at, stop = "", None, cmd.rfind("$?"), flat.rstrip(" \t\n;"), len(cmd), len(cmd)
    if last >= 0:
        at, stop = max(flat.rfind(";", 0, last), flat.rfind("\n", 0, last)), re.compile(r"[;\n]|\Z").search(flat, last).start()
        m, core, rest = SAY.fullmatch(flat, at + 1, stop), flat[:max(at, 0)].rstrip(" \t\n;"), flat[stop:].rstrip(" \t\n;")
        if not m or "$?" in cmd[:at] or re.search(r"\\[\\\"$]", cmd[at:stop]) or re.search(r"\brc\b", cmd[:at] + cmd[stop:]) \
                or "&&" in rest or not all(READER.match(s) for p in stages(rest) for s in p):
            return ""   # not a plain echo, another $?, rc in use, or more than plain reads after it
    if not all(PROSE.fullmatch(q[0]) or at < q.start() < stop for q in SIMPLE.finditer(cmd)):
        return ""   # a script in quotes (bash -c 'job | tail'): its own code may be lost in there
    lines = re.split(r"[;\n]", core)
    job = stages(lines[-1])   # the statement whose code counts, cut at its &&
    if m and all(IDLE.match(s) or not WORD.match(s)[1] or len(lines) > 1 and READER.match(s) for p in job for s in p):
        return ""   # none, or an assignment, a sleep, a read after the job: not the job itself
    if any(len(p) > 1 for p in job) and not LEAD.match(core):
        # one pipeline, the last command: pipefail reaches nothing else, and an && before it reads no pipeline
        if len(job[-1]) < 2 or sum(len(p) > 1 for p in stages(core)) > 1 or RISKY.search(cmd[:len(core)]) or not all(map(WHOLE.fullmatch, job[-1][1:])):
            return ""
        start = "set -o pipefail; "
    form = start + cmd
    if m:
        text = re.sub(r"'[^']*'|\"[^\"]*\"|\$\?[\w\[]?", lambda q: q[0] if q[0][0] == "'" else CODE.sub(
            lambda c: "${rc}" if c[1] else "$rc", q[0]), cmd[m.start(1):m.end(1)])
        form = start + cmd[:m.start(1)] + "rc=$?; " + text + cmd[stop:stop + len(rest)] + "; exit $rc"
    return "" if form == cmd or masked(form) else "\nThis command in its safe form, send it as it is:\n" + form


def stages(text):
    """The statements of a text, each as the list of its pipeline stages."""
    return [PIPE.split(p) for p in SPLIT.split(text) if p.strip()]


def masked(cmd):
    cmd = GAP.sub("\n", cmd)
    piped, cmd = "pipefail" in cmd, bare(TARGET.sub(r"\1\3", cmd))
    while SUBST.search(cmd):
        cmd = SUBST.sub("$x", cmd)
    cmd = cmd.rstrip(" \t\n;)}")
    last = None
    for m in ECHO.finditer(cmd):
        last = m if m[1] else last
    if last and not ERREXIT.search(cmd[:last.start()]) and not RESTORE.search(cmd[last.end():]):
        return True
    # in the log of the job itself, then only reads: nothing carries the code out. shortcut: the last 20 such lines, each one splits the text
    for m in [m for m in LOGGED.finditer(cmd) if m[1]][-20:]:
        after = [s for part in SPLIT.split(cmd[m.end():]) for s in PIPE.split(part) if s.strip()]
        if after and all(READER.match(s) for s in after) and not ERREXIT.search(cmd[:m.start()]) \
                and re.search(r">\s*" + re.escape(m[1]) + r"(?![\w./-])", SPLIT.split(cmd[:m.start()])[-1]):
            return True
    ends = SPLIT.split(cmd)
    if DATE.match(ends[-1]):   # it only says when the job ended
        ends = [e for e in ends if e.strip() and not DATE.match(e)] or ends
    stages = PIPE.split(ends[-1])
    if piped or all(READER.match(s) or FILTER.match(s) for s in stages):
        return False
    while GREP.match(stages[-1]) and len(stages) > 1:
        stages.pop()
    return len(stages) > 1 and bool(FILTER.match(stages[-1]))


class Slow(BaseException):
    """The CPU time is up. No Exception: a handler for errors must not take it."""


def slow(*_):
    raise Slow


def refusal(cmd, back, agent):
    """Why this command is refused, "" when it may run."""
    try:   # a missing module or an error in it never turns the older checks off
        from wait_guard_procs import TEXT, bytext
        text = bytext(nodoc(cmd))
    except Exception:
        text = False
    reason = TEXT + " " if text else ""
    wait = not agent and not back and waits(cmd)
    if wait:
        reason += WAIT + " "
    if (wait or back) and masked(cmd):   # a wait is sent again in the background: say both in one refusal
        reason += MASK
        try:   # past its time, or on an error: no form, but still refused
            signal.setitimer(signal.ITIMER_VIRTUAL, FORM_S)
            reason += "" if text else safe(cmd)
        except (Exception, Slow):
            pass
    return reason


def main():
    try:
        d = json.load(sys.stdin)
        if os.environ.get("AGENT_WAIT_GUARD") == "0" or d.get("tool_name") != "Bash":
            return
        try:
            signal.signal(signal.SIGVTALRM, slow)
            signal.setitimer(signal.ITIMER_VIRTUAL, CHECK_S)
            reason = refusal(d["tool_input"]["command"], d["tool_input"].get("run_in_background"), d.get("agent_id"))
            signal.signal(signal.SIGVTALRM, signal.SIG_IGN)
        except Slow:
            reason = LONG
        if reason:
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                              "permissionDecision": "deny", "permissionDecisionReason": reason}}))
    except Exception:
        pass


main()
