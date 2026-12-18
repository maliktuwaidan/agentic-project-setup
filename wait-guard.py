#!/usr/bin/env python3
"""agent-wait-guard: PreToolUse hook on Bash. Denies an until/while loop that sleeps and polls a file or output (grep, rg, [ -e|-f|-s ]),
and, unless the call runs in the background, any loop with a sleep of 10 s or more and any sleep of 60 s or more. Short retries pass.
The main session ends its turn instead; the completion notice wakes it. A subagent (agent_id set) may wait. AGENT_WAIT_GUARD=0 off.
A missing agent_id is read as the main session; if a client ever sets agent_id there, the guard just allows (fails open)."""
import json
import os
import re
import sys

LOOP = re.compile(r"\b(?:until|while)\b(.*?)[;\n]\s*do\b(.*?)\bdone\b", re.S)
POLL = re.compile(r"\b(?:grep|rg)\b|\[\s*-[efs]\s|\btest\s+-[efs]\s")
TEXT = re.compile(r"<<-?\s*(['\"]?)(\w+)\1.*?\n\s*\2\b|'[^']*'|\"(?:\\.|[^\"\\])*\"", re.S)   # heredoc bodies and quoted text only mention a sleep
ANYLOOP = re.compile(r"\b(?:for|until|while)\b[^\n;]*[;\n]\s*do\b(.*?)\bdone\b", re.S)
SLEEP = re.compile(r"(?:^|[;&|(\n{]|\bdo\b|\bthen\b|\belse\b)\s*(?:rtk\s+)?sleep\s+(\d+(?:\.\d+)?)([smh]?)\b(?!\s*&(?!&))")
LOOP_S, SLEEP_S = 10, 60
REASON = ("Main session: do not wait in the foreground (a loop that sleeps, or a long sleep). Run the wait in the "
          "background and end the turn with one line: the completion notice wakes you (token-cost section 3). AGENT_WAIT_GUARD=0 turns this off.")


def longest(text):
    """Seconds of the longest foreground sleep in this text; 0 when there is none."""
    return max((float(n) * {"m": 60, "h": 3600}.get(u, 1) for n, u in SLEEP.findall(text)), default=0)


def waits(cmd, background):
    if any("sleep" in m.group(0) and POLL.search(m.group(1)) for m in LOOP.finditer(cmd)):
        return True
    if background:
        return False
    cmd = TEXT.sub(" '' ", cmd)
    return longest(cmd) >= SLEEP_S or any(longest(";" + m.group(1)) >= LOOP_S for m in ANYLOOP.finditer(cmd))


def main():
    try:
        d = json.load(sys.stdin)
        if os.environ.get("AGENT_WAIT_GUARD") == "0" or d.get("tool_name") != "Bash" or d.get("agent_id"):
            return
        if waits(d["tool_input"]["command"], d["tool_input"].get("run_in_background")):
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                              "permissionDecision": "deny", "permissionDecisionReason": REASON}}))
    except Exception:
        pass


main()
