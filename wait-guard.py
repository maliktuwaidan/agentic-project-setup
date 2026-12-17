#!/usr/bin/env python3
"""agent-wait-guard: PreToolUse hook on Bash. Denies an until/while loop that sleeps and polls a file or output (grep, rg, [ -e|-f|-s ]).
The main session ends its turn instead; the completion notice wakes it. A subagent (agent_id set) may wait. AGENT_WAIT_GUARD=0 off.
A missing agent_id is read as the main session; if a client ever sets agent_id there, the guard just allows (fails open)."""
import json
import os
import re
import sys

LOOP = re.compile(r"\b(?:until|while)\b(.*?)[;\n]\s*do\b(.*?)\bdone\b", re.S)
POLL = re.compile(r"\b(?:grep|rg)\b|\[\s*-[efs]\s|\btest\s+-[efs]\s")
REASON = ("Main session: do not wait on a background job in a loop; end the turn with one line, "
          "the completion notice wakes you (token-cost section 3). AGENT_WAIT_GUARD=0 turns this off.")


def main():
    try:
        d = json.load(sys.stdin)
        if os.environ.get("AGENT_WAIT_GUARD") == "0" or d.get("tool_name") != "Bash" or d.get("agent_id"):
            return
        cmd = d["tool_input"]["command"]
        for m in LOOP.finditer(cmd):
            if "sleep" in m.group(0) and POLL.search(m.group(1)):
                print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                  "permissionDecision": "deny", "permissionDecisionReason": REASON}}))
                return
    except Exception:
        pass


main()
