#!/usr/bin/env python3
"""agent-rtk-hook: PreToolUse hook on Bash in front of `rtk hook claude`, which rewrites a command to its short-output form.
In auto mode a compound command stays as written: the permission classifier refuses the rewritten form more often.
It never denies or blocks: anything wrong is exit 0 with no output, and the command runs as written."""
import json
import os
import re
import shutil
import subprocess
import sys

# One simple command, or no match. Whatever is hard to judge (substitution, heredoc, comment, line continuation, open quote)
# does not match either. The alternatives start with different characters, so a long command is read in linear time.
SIMPLE = re.compile(r"""(?:
    [^'"\\`$&|;()<>\#\n]
  | '[^']*'
  | "(?:[^"\\`$]|\\.|\$\{\w+\}|\$(?![({\[]))*"
  | \\[^\n]
  | \$\{\w+\} | \$(?![({\['])
  | (?<=[^\s<>&])\#
  | <(?![<(])&? | >(?![(|])&? | &>(?![(|])
)+""", re.X | re.S)


def main():
    data = sys.stdin.buffer.read()
    event = json.loads(data)
    command = event["tool_input"]["command"]
    if not isinstance(command, str) or (event.get("permission_mode") == "auto" and not SIMPLE.fullmatch(command.strip())):
        return
    # this hook is called by a link named rtk: on PATH it would start itself without end, so take the first rtk that is not it
    found = (shutil.which("rtk", path=d) for d in [*os.get_exec_path(), os.path.expanduser("~/.local/bin")])
    rtk = next((p for p in found if p and os.path.realpath(p) != os.path.realpath(__file__)), None)
    if not rtk:
        return
    r = subprocess.run([rtk, "hook", "claude"], input=data, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
    if r.returncode == 0:   # another code could block the command
        sys.stdout.buffer.write(r.stdout)
        sys.stdout.buffer.flush()


try:
    main()
except Exception:
    pass
