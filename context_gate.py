"""context_gate: which tool calls the context gate refuses in a main session over AGENT_CONTEXT_GATE, and the refusal text.
Imported by agent-context-nudge, which reads the context size. Refused: an Agent that is no review, a Workflow, `agent-forge
pr land`, `agent-auto ship`, and an Edit or Write of anything but a note (state, handover, plan, memory, lessons) or a temp file."""
import os
import re

GATE = ("Context is {}k tokens (over {}k): no new agent, workflow, ship or edit from this session. Hand off instead: write what is "
        "done and what is left to the plan or state file, then a fresh session that reads only that file does the rest "
        "(start_session, or hand_off_to_session), or ask the owner (wrap-up or the question tool) (token-cost section 1). "
        "Edit and Write still pass on a .md, .txt or .json file named state, handover, plan, progress, todo, notes, open-items or "
        "lessons (task-state.md) or in a plans/ or handover/ folder, on a .md or .txt checklist, resume or brief, on docs/lessons/, on "
        "Claude's own plans and memory, and on temp files. Writing the file through Bash is no way around this, and the owner's yes does "
        "not lift it: only AGENT_CONTEXT_GATE=0 in the settings `env` does, for the owner to set. A review "
        "still runs: an Agent call passes when its subagent_type holds a word starting \"review\" (pr-reviewer, code-reviewer, differential-review:...) or its description starts with \"Review\" or \"Re-review\" (also after Code, Spec, "
        "Security, Quality, Final or Branch); a fork never (token-cost section 4).")
LAND = re.compile(r"(?:^|[;&|(\n])\s*(?:rtk\s+)?(?:agent-forge\s+pr\s+land|agent-auto\s+ship)\b")   # at a command start: a grep or echo of it passes
REVIEWER = re.compile(r"(?i)(?:^|[^a-z])review")   # pr-reviewer, x:code-reviewer, differential-review:...; not preview
REVIEW_TASK = re.compile(r"(?i)\s*(?:(?:code|spec|security|quality|final|branch)\s+)?(?:re-?)?review\b")   # "Re-review Task 2"; not "Fix review findings"
# shortcut: both rules trust the model's own label ("Review and fix ..." passes); the gate is a cost control, tighten if misused
# a whole word of the file name (task-state.md, not restated.md), or any file in a plans or handover folder; never a code extension
NOTE = re.compile(r"(?i)(?:/(?:plans|handovers?)/.*|[/_.-](?:state|hand[_-]?off|handover|plan|progress|todo|notes|open[_-]items|lessons)"
                  r"(?:[_.-][^/]*)?)\.(?:md|txt|json)$|[/_.-](?:checklist|resume|brief)(?:[_.-][^/]*)?\.(?:md|txt)$")   # resume.json is data
CLAUDE = re.compile(r"/(?:plans/.|projects/[^/]+/memory/.|agent-stack/lessons-inbox\.md$)")   # below the Claude config folder


def note(path, cwd):
    """True for a file the hand-off itself needs. Judged on the real path: neither `..` nor a symlink leads out of temp.
    Claude's own folders also match by their written name (plans or memory may be a symlink to another disk), unless it holds
    a `..`: behind a symlink that leads elsewhere than the text says."""
    if not isinstance(path, str) or not path:
        return False
    try:
        full = os.path.join(cwd if isinstance(cwd, str) else "", os.path.expanduser(path))
        if len(full) > 4096:   # over PATH_MAX no tool can open it, and NOTE is quadratic
            return False
        p = os.path.realpath(full)
    except ValueError:   # a NUL or half a surrogate pair: no file has that name
        return False
    if any(p.startswith(os.path.realpath(d) + os.sep) for d in ("/tmp", "/var/tmp", os.environ.get("TMPDIR")) if d):
        return True
    home = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    written = p if ".." in full.split(os.sep) else os.path.normpath(full)
    own = any(f.startswith(h + os.sep) and CLAUDE.match(f[len(h):])
              for h in (os.path.realpath(home), os.path.normpath(home)) for f in (p, written))
    return bool(own or "/docs/lessons/" in p or NOTE.search(p))


def gated(hook):
    """True for a call that is refused over the limit."""
    name, inp = hook.get("tool_name"), hook.get("tool_input")
    inp = inp if isinstance(inp, dict) else {}   # a malformed input is judged as empty: an Agent or Edit is refused, not passed
    if name in ("Edit", "Write"):
        return not note(inp.get("file_path"), hook.get("cwd"))
    if name == "Bash":
        return isinstance(inp.get("command"), str) and bool(LAND.search(inp["command"]))
    kind, desc = str(inp.get("subagent_type") or "").lower(), str(inp.get("description") or "")
    review = kind != "fork" and (REVIEWER.search(kind) or REVIEW_TASK.match(desc))   # reviews are never cut
    return name == "Workflow" or name == "Agent" and not review
