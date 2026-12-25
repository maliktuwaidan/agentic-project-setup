#!/usr/bin/env python3
"""agent-wait-guard: PreToolUse hook on Bash, two checks, main session only. AGENT_WAIT_GUARD=0 turns both off.
Wait (foreground calls): denies an until/while loop that sleeps and polls a file or output (grep, rg, [ -e|-f|-s ]),
any loop with a sleep of 10 s or more, any sleep of 60 s or more, and a tail that waits (--pid, -f, -F, --follow, --retry) unless it is
detached or under a timeout below 60 s. Short retries pass. The main session ends its turn instead; the completion notice wakes it.
Masked exit code (background calls): denies a command that echoes $? and does not restore it, or whose last pipeline has a filter
(tee, tail, head, cut, sed, ...) and after it only filters and grep, without pipefail: its notice says "exit code 0" whatever failed.
A plain read (cat, git log, docker ps, ...) into a filter passes. `echo $? > file` passes: the file keeps the code. Not when it is
appended to the log of the command right before it and only reads (tail, cat, grep, ...) follow: their code is the notice.
The refusal carries the same command in a form that keeps the code, when safe() is sure of one.
A subagent (agent_id set) is not checked: it may wait, and it waits on a marker file, not on the notice. A missing agent_id is
read as the main session; if a client ever sets agent_id there, the guard just allows (fails open)."""
import bisect
import json
import os
import re
import sys

LOOP = re.compile(r"\b(?:until|while)\b(.*?)[;\n]\s*do\b(.*?)\bdone\b", re.S)
POLL = re.compile(r"\b(?:grep|rg)\b|\[\s*-[efs]\s|\btest\s+-[efs]\s")
HERE = re.compile(r"(?<!<)<<-?[ \t]*(['\"]?|\\)([\w-]+)(?:\1|(?<=\w))")
QUOTED = re.compile(r"\\.|'[^']*'|\"(?:\\.|[^\"\\])*\"|(?<!\S)#[^\n]*", re.S)
SUBST = re.compile(r"\$\([^()]*\)")
ANYLOOP = re.compile(r"\b(?:for|until|while)\b[^\n;]*[;\n]\s*do\b(.*?)\bdone\b", re.S)
SLEEP = re.compile(r"(?:^|[;&|(\n{]|\bdo\b|\bthen\b|\belse\b)\s*(?:rtk\s+)?sleep\s+(\d+(?:\.\d+)?)([smh]?)\b(?!\s*&(?!&))")
LOOP_S, SLEEP_S, MAX_FORM = 10, 60, 1500
GAP = re.compile(r"\n\s+")   # blank lines and indent: thousands of them take seconds in the patterns below
CODE = re.compile(r"\$\?(?=([\w\[])?)")
START = r"(?:^|[;|({\n]|(?<!&)&|\b(?:do|then|else)\b)\s*"   # where a command starts, except after &&: that one runs on success only
ECHO = re.compile(START + r"(?:echo|printf)\b[^\n;&|]*\$(?:\?|\{?PIPESTATUS)(?![^\n;&|)]*(?<!2)>\s*(?!/dev/)[^&>\s])")   # not when it goes to a file
ERREXIT = re.compile(START + r"set\s+-\w*e")
RESTORE = re.compile(r"(?:^|[;&|({\n]|\b(?:do|then|else)\b)\s*(?:(?:exit|return)\s+(?!0\b|\"?\$\?)[\"$\w]|(?:\[|\(\(|test\s|false\b)[^\n;|]*$)")
LOGGED = re.compile(START + r"(?:echo|printf)\b[^\n;&|]*\$(?:\?|\{?PIPESTATUS)[^\n;&|]*>>\s*([^\s;&|)'\"]+)[^\n;&|]*")   # the code goes at the end of a file
TARGET = re.compile(r"(>\s*)(['\"])([^\s'\"`()]+)\2")   # a quoted file name after a redirect
SPLIT = re.compile(r";|\n|&&|\|\||(?<![>|])&(?!>)")
PIPE = re.compile(r"(?<!>)\|&?")
FILTER = re.compile(r"\s*(?:rtk\s+)?(?:tee|tail|head|cut|sed|sort|tr|uniq|cat|wc)\b")   # grep alone passes: its code is an answer
GREP = re.compile(r"\s*(?:rtk\s+)?grep\b")
OPTS = r"(?:\s+-[^\s=]+=\S+|\s+-[^\s=]+\s+[^\s-]\S*)*\s+"   # options before a subcommand: --a=b, -n x
TIMEOUT = r"timeout(?:\s+-(?:[ks]|-signal|-kill-after)\s+\S+|\s+-(?!(?:[ks]|-signal|-kill-after)\s)\S+)*\s+"
PRE = (r"(?:[({]\s*|(?:\w+=(?:\s''\s|\"[^\"]*\"|[^\s\"'])*|rtk(?:\s+bypass)?|sudo(?:\s+-u\s+\S+|\s+-(?!u\b)\w+)*"
       r"|" + TIMEOUT + r"\d\S*)\s+)*")   # VAR=x, sudo, timeout N, rtk or ( before a command
TAIL = re.compile(r"\s*(?:(?:do|then|else|elif|if|while|until|!)\s+)*(" + PRE + r")(?:/\S*/)?tail\s(.*)", re.S)
FOLLOW = re.compile(r"\s-(?:-(?:pid|follow|retry)\b|[\dcnqsvz+]*[fF])")   # -f, -F, -fn5, -n5f, --pid=N, --pid N
LIMIT = re.compile(r"\b" + TIMEOUT + r"(\d+(?:\.\d+)?)([smhd]?)")
CLOSE = re.compile(r"\s*(?:done\b|[)}])")
ECHO_END = re.compile(r"[;\n][ \t]*((?:echo|printf)\b(?:[^\n;&|<>()`\"'\\#{}]|\"(?:[^\"`\\]|\\[^$`\"\\\n])*\"|'[^'\n]*')*(?:>&2)?)\s*")
# no safe form: a heredoc without its end, a trap (it runs on the exit and sees the code), a detached command, $'...' (QUOTED misreads its end)
DOUBT = re.compile(r"(?<!<)<<(?!<)|\btrap\b|(?<![<>&|])&(?![>&])|\$(?=\s)")
STATUS = re.compile(r"\$(?:\?|\{?PIPESTATUS)")
# the code after these is not the job's own: job || true, if ... fi, { ...; }, ! job
SWALLOW = re.compile(r"\|\||\b(?:fi|done|esac)\s*$|^\s*[)}]|(?:^|&)\s*!\s")
IDLE = re.compile(r"\s*(?:(?:cd|chmod|cp|export|false|kill|ln|mkdir|mv|rm|sleep|test|touch|true|unset|wait)\b|\w+=\S*\s*$|[:\[])")
# not together with pipefail: these can read a status, or run code that is not in the command
READS = re.compile(r"\|\||\b(?:case|done|eval|exec|if|set|shopt|source|until|while)\b|(?:^|[;&|\n({])\s*[!.]\s")
# pipefail turns a good run of these into a failure: SIGPIPE (head, yes, sed 5q), no match (grep), files that differ (diff)
RISKY = re.compile(r"\b(?:head|\w*grep|rg|diff|cmp|yes)\b|\bsed\b[^\n]*[qQ]")
READER = re.compile(   # no code worth keeping
    r"\s*" + PRE + r"(?:(?:[bxz]?zcat|awk|cat|curl|cut|date|df|diff|dmesg|du|echo|find|free|grep|head|journalctl|jq|ls|printenv|printf|ps|rg|sha256sum|sed|sort|ss|stat|tail|tr|uname|uniq|wc|zgrep)\b"
    r"|env\s*(?:\||$)|git(?:\s+-[Cc]\s+\S+|\s+--no-pager)*\s+(?:(?:blame|describe|diff|grep|log|ls-files|ls-remote|ls-tree|reflog|rev-list|rev-parse|shortlog|show|status)\b"
    r"|(?:branch|tag)\b(?![^|]*\s-[dDmMcCf]\b)|(?:stash|worktree)\s+list\b)|gh\s+\w+\s+(?:list|view)\b"
    r"|docker(?:\s+compose)?" + OPTS + r"(?:images|inspect|logs|port|ps|stats|top)\b|kubectl" + OPTS + r"(?:describe|get|logs|top)\b"
    r"|systemctl(?:\s+-\S+)*\s+(?:cat|list-\w+|show|status)\b)")
WAIT = ("Main session: do not wait in the foreground (a loop that sleeps, a long sleep, `tail --pid`, `tail -f`). Send the same command "
        "with run_in_background and end the turn with one line: the completion notice wakes you (token-cost section 3). A `tail -f` "
        "never ends by itself: put `timeout N` before it or add `--pid=N`. AGENT_WAIT_GUARD=0 turns this off.")
MASK = ("This background command hides its exit code, so a failure is reported as \"exit code 0\". Use `<cmd> > file 2>&1` alone, or "
        "`set -o pipefail; <cmd> 2>&1 | tee file` (not with head), or `<cmd> > file 2>&1; rc=$?; tail file; exit $rc`. AGENT_WAIT_GUARD=0 turns this off.")


def nodoc(cmd, pad=False):
    """The command without its heredocs (the rest of a first line stays); pad keeps every position. One pass over the lines: a single
    pattern for start, body and end took 10 s on thousands of starts, longer than the hook may run."""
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
            end = spans[i][1]
            out += [cmd[at:m.start()], " " * (pos - m.start() if pad else 1), cmd[pos:line], " " * (end - line) if pad else ""]
            at = pos = end
    return "".join(out) + cmd[at:]


def bare(cmd):
    """The command without heredoc bodies, comments and quoted text, which only mention things; a double-quoted string keeps its variables."""
    return QUOTED.sub(lambda m: '"%s"' % " ".join(re.findall(r"(?<!\\)\$(?:\?|\{?\w+)", m[0])) if m[0][0] == '"' else " '' " if m[0][0] == "'" else " ", nodoc(cmd))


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
            if m and FOLLOW.search(" " + m[2].split("-- ")[0]):
                t = LIMIT.search(m[1])
                if not t or not 0 < float(t[1]) * {"m": 60, "h": 3600, "d": 86400}.get(t[2], 1) < SLEEP_S:
                    return True
    return False


def waits(cmd):
    cmd = nodoc(GAP.sub("\n", cmd))   # LOOP takes seconds on a long script body
    if any("sleep" in m.group(0) and POLL.search(m.group(1)) for m in LOOP.finditer(cmd)):
        return True
    cmd = bare(cmd)
    return longest(cmd) >= SLEEP_S or any(longest(";" + m.group(1)) >= LOOP_S for m in ANYLOOP.finditer(cmd)) or follows(cmd)


def safe(cmd):
    """The refusal text with this command in a form that keeps its exit code; "" on any doubt. Text, not updatedInput: when two hooks
    of a call rewrite it only one wins, and the output filter (rtk) rewrites most calls, so the masked command could still run."""
    doc = nodoc(cmd, True)
    flat = QUOTED.sub(lambda m: " " * len(m[0]), doc)   # same length: a position in it is a position in cmd
    if DOUBT.search(flat) or any(m[0][0] == '"' and ("$(" in m[0] or "`" in m[0]) for m in QUOTED.finditer(doc)):
        return ""   # "$(...)" can hold more quotes, and QUOTED misreads where those end
    start, put, rest, core, last = "", "", "", cmd, cmd.rfind("$?")
    stop = re.compile(r"[;\n]|\Z").search(flat, last).start() if last >= 0 else 0
    m = ECHO_END.fullmatch(cmd, max(0, flat.rfind(";", 0, last), flat.rfind("\n", 0, last)), stop) if last >= 0 else None   # the last $? is in a plain echo
    if STATUS.search(bare(cmd[:m.start()] + "\n" + cmd[stop:] if m else cmd)):   # another code is read or kept: which one counts is not ours to say
        return ""
    if m:
        quoted, rest, after = flat[m.start()] == " ", cmd[stop:].rstrip(" \t\n;"), flat[stop:].rstrip(" \t\n;")
        if re.search(r"[(){}]", after) or re.search(r"`|\$\(|\brc\b", rest) or any(s not in ";\n" for s in SPLIT.findall(after)) \
                or not all(READER.match(s) for part in SPLIT.split(after) if part.strip() for s in PIPE.split(part)) \
                or doc[stop:] != cmd[stop:]:
            return ""   # more than plain reads after the echo
        core, flat = cmd[:m.start()], flat[:m.start()].rstrip(" \t\n;")
        lines = re.split(r"[;\n]", flat)
        if SWALLOW.search(lines[-1]) or re.search(r"\brc\b", core) or len(PIPE.split(lines[-1])) > 1 and not masked(core) \
                and not re.search(r"\bset\s+-\w*o\s+pipefail\b", flat):
            return ""   # the echo prints another code than the job's, or rc is in use
        text = re.sub(r"'[^']*'|\"[^\"]*\"|\$\?[\w\[]?", lambda q: q[0] if q[0][0] == "'" else CODE.sub(
            lambda c: "${rc}" if c[1] else "$rc", q[0]), m[1])
        if quoted or not flat.strip() or flat[-1] in "&|" or text == m[1] or re.search(r"\$(?:[$(']|\{?(?:rc\b|PIPESTATUS))", m[1]) \
                or len(lines) > 1 and all(READER.match(s) or IDLE.match(s) for part in SPLIT.split(lines[-1]) for s in PIPE.split(part)):
            return ""   # inside quotes, no command before it, detached, no $?, its own $rc, or the code of a read or a sleep after the job
        put = "rc=$?; " + text
    if masked(core):
        pipes = [p for p in map(PIPE.split, SPLIT.split(flat)) if len(p) > 1]
        # one pipeline, the last command: pipefail reaches nothing else, and an && before it reads no pipeline. Its filters read to the end
        if len(pipes) != 1 or READS.search(flat) or RISKY.search(core) or not all(map(FILTER.match, pipes[0][1:])):
            return ""
        start = "set -o pipefail; "
        if masked(start + core):
            return ""
    form = start + (cmd[:m.start(1)] + put + rest + "; exit $rc" if m else cmd)
    if form == cmd or masked(form) or m and not bare(form).endswith("; exit $rc"):   # the new end is inside a comment or after a backslash
        return ""
    if len(form) > MAX_FORM:
        steps = ("start it with `%s`" % start if start else "", "put `%s` in place of the echo" % put if rest else "",
                 "end it with `%s; exit $rc`" % ("" if rest else put) if m else "")
        return "\nFor this command: " + " and ".join(filter(None, steps))
    return "\nThis command in its safe form, send it as it is:\n" + form


def masked(cmd):
    cmd = GAP.sub("\n", cmd)
    piped, cmd = "pipefail" in cmd, bare(TARGET.sub(r"\1\3", cmd))
    while SUBST.search(cmd):
        cmd = SUBST.sub("$x", cmd)
    cmd = cmd.rstrip(" \t\n;)}")
    last = None
    for last in ECHO.finditer(cmd):
        pass
    if last and not ERREXIT.search(cmd[:last.start()]) and not RESTORE.search(cmd[last.end():]):
        return True
    for m in LOGGED.finditer(cmd):   # in the log of the job itself, then only reads: nothing carries the code out
        after = [s for part in SPLIT.split(cmd[m.end():]) for s in PIPE.split(part) if s.strip()]
        if after and all(READER.match(s) for s in after) and not ERREXIT.search(cmd[:m.start()]) \
                and re.search(r">\s*" + re.escape(m[1]) + r"(?![\w./-])", SPLIT.split(cmd[:m.start()])[-1]):
            return True
    end = SPLIT.split(cmd)[-1]
    stages = PIPE.split(end)
    if piped or all(READER.match(s) or FILTER.match(s) for s in stages):
        return False
    while GREP.match(stages[-1]) and len(stages) > 1:
        stages.pop()
    return len(stages) > 1 and bool(FILTER.match(stages[-1]))


def main():
    try:
        d = json.load(sys.stdin)
        if os.environ.get("AGENT_WAIT_GUARD") == "0" or d.get("tool_name") != "Bash" or d.get("agent_id"):
            return
        cmd = d["tool_input"]["command"]
        if d["tool_input"].get("run_in_background"):
            reason = MASK + safe(cmd) if masked(cmd) else ""
        else:   # sent again in the background it meets masked(): say that too, in one refusal
            reason = WAIT + (" " + MASK + safe(cmd) if masked(cmd) else "") if waits(cmd) else ""
        if reason:
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                              "permissionDecision": "deny", "permissionDecisionReason": reason}}))
    except Exception:
        pass


main()
