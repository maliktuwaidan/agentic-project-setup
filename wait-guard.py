#!/usr/bin/env python3
"""agent-wait-guard: PreToolUse hook on Bash, two checks, main session only. AGENT_WAIT_GUARD=0 turns both off.
Wait (foreground calls): denies an until/while loop that sleeps and polls a file or output (grep, rg, [ -e|-f|-s ]),
any loop with a sleep of 10 s or more and any sleep of 60 s or more. Short retries pass. The main session ends its turn instead;
the completion notice wakes it.
Masked exit code (background calls): denies a command that echoes $? and does not restore it, or whose last pipeline has a filter
(tee, tail, head, cut, sed, ...) and after it only filters and grep, without pipefail: its notice says "exit code 0" whatever failed.
A plain read (cat, git log, docker ps, ...) into a filter passes. `echo $? > file` passes: the file keeps the code. Not when it is
appended to the log of the command right before it and only reads (tail, cat, grep, ...) follow: their code is the notice.
A subagent (agent_id set) is not checked: it may wait, and it waits on a marker file, not on the notice. A missing agent_id is
read as the main session; if a client ever sets agent_id there, the guard just allows (fails open)."""
import json
import os
import re
import sys

LOOP = re.compile(r"\b(?:until|while)\b(.*?)[;\n]\s*do\b(.*?)\bdone\b", re.S)
POLL = re.compile(r"\b(?:grep|rg)\b|\[\s*-[efs]\s|\btest\s+-[efs]\s")
HEREDOC = re.compile(r"(?<!<)<<-?\s*(['\"]?|\\)([\w-]+)(?:\1|(?<=\w))([^\n]*)\n(?:.*?\n)?\s*\2\b", re.S)
QUOTED = re.compile(r"\\.|'[^']*'|\"(?:\\.|[^\"\\])*\"|(?<!\S)#[^\n]*", re.S)
SUBST = re.compile(r"\$\([^()]*\)")
ANYLOOP = re.compile(r"\b(?:for|until|while)\b[^\n;]*[;\n]\s*do\b(.*?)\bdone\b", re.S)
SLEEP = re.compile(r"(?:^|[;&|(\n{]|\bdo\b|\bthen\b|\belse\b)\s*(?:rtk\s+)?sleep\s+(\d+(?:\.\d+)?)([smh]?)\b(?!\s*&(?!&))")
LOOP_S, SLEEP_S = 10, 60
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
READER = re.compile(   # no code worth keeping, also after VAR=x, sudo, timeout N, rtk or (
    r"\s*(?:[({]\s*|(?:\w+=(?:\s''\s|\"[^\"]*\"|[^\s\"'])*|rtk(?:\s+bypass)?|sudo(?:\s+-u\s+\S+|\s+-(?!u\b)\w+)*"
    r"|timeout(?:\s+-[ks]\s+\S+|\s+-(?![ks]\s)\S+)*\s+\d\S*)\s+)*"
    r"(?:(?:[bxz]?zcat|awk|cat|curl|cut|date|df|diff|dmesg|du|echo|find|free|grep|head|journalctl|jq|ls|printenv|printf|ps|rg|sha256sum|sed|sort|ss|stat|tail|tr|uname|uniq|wc|zgrep)\b"
    r"|env\s*(?:\||$)|git(?:\s+-[Cc]\s+\S+|\s+--no-pager)*\s+(?:(?:blame|describe|diff|grep|log|ls-files|ls-remote|ls-tree|reflog|rev-list|rev-parse|shortlog|show|status)\b"
    r"|(?:branch|tag)\b(?![^|]*\s-[dDmMcCf]\b)|(?:stash|worktree)\s+list\b)|gh\s+\w+\s+(?:list|view)\b"
    r"|docker(?:\s+compose)?" + OPTS + r"(?:images|inspect|logs|port|ps|stats|top)\b|kubectl" + OPTS + r"(?:describe|get|logs|top)\b"
    r"|systemctl(?:\s+-\S+)*\s+(?:cat|list-\w+|show|status)\b)")
WAIT = ("Main session: do not wait in the foreground (a loop that sleeps, or a long sleep). Run the wait in the "
        "background and end the turn with one line: the completion notice wakes you (token-cost section 3). AGENT_WAIT_GUARD=0 turns this off.")
MASK = ("This background command hides its exit code, so a failure is reported as \"exit code 0\". Use `<cmd> > file 2>&1` alone, or "
        "`set -o pipefail; <cmd> 2>&1 | tee file` (not with head), or `<cmd> > file 2>&1; rc=$?; tail file; exit $rc`. AGENT_WAIT_GUARD=0 turns this off.")


def bare(cmd):
    """The command without heredoc bodies, comments and quoted text, which only mention things; a double-quoted string keeps its variables."""
    return QUOTED.sub(lambda m: '"%s"' % " ".join(re.findall(r"(?<!\\)\$(?:\?|\{?\w+)", m[0])) if m[0][0] == '"' else " '' " if m[0][0] == "'" else " ",
                      HEREDOC.sub(lambda m: " " + m[3], cmd))


def longest(text):
    """Seconds of the longest foreground sleep in this text; 0 when there is none."""
    return max((float(n) * {"m": 60, "h": 3600}.get(u, 1) for n, u in SLEEP.findall(text)), default=0)


def waits(cmd):
    cmd = HEREDOC.sub(lambda m: " " + m[3], cmd)   # LOOP takes seconds on a long script body
    if any("sleep" in m.group(0) and POLL.search(m.group(1)) for m in LOOP.finditer(cmd)):
        return True
    cmd = bare(cmd)
    return longest(cmd) >= SLEEP_S or any(longest(";" + m.group(1)) >= LOOP_S for m in ANYLOOP.finditer(cmd))


def masked(cmd):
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
            reason = MASK if masked(cmd) else ""
        else:
            reason = WAIT if waits(cmd) else ""
        if reason:
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                              "permissionDecision": "deny", "permissionDecisionReason": reason}}))
    except Exception:
        pass


main()
