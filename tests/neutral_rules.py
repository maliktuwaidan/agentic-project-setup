"""Checks of tests/neutral-rules-test.sh: the kit's rule texts work for any AI (KIT-1) and can be traced step by step (KIT-2).
Usage: neutral_rules.py <kit dir>. Prints one line per problem, exit 1 when there is any."""
import re, sys
from pathlib import Path

KIT = Path(sys.argv[1])
# prefix -> file: every step ID lives in the file its prefix names
FILES = {"CORE": "03-AGENTS.md", "MAIN": "03b-MAIN.md", "ICM": "03c-ICM.md", "DETAIL": "03d-DETAIL.md", "AUTO": "03e-AUTO.md",
         "REPLY": "output-styles/agent-stack.md", "WORK": "agents/lean-worker.md", "TOK": "skills/token-cost/SKILL.md",
         "GOT": "skills/token-cost/gotchas.md", "LES": "skills/lesson/SKILL.md", "CLEAN": "skills/lesson/cleanup.md",
         "HIC": "skills/lesson/hiccups.md", "PRJ": "project-template/AGENTS.md", "STD": "project-template/CODING_STANDARDS.md",
         "DEP": "project-template/docs/DEPLOY.md", "KIT": "AGENTS.md"}
GENERATED = {"WEB": "lib/init-components.sh", "BRAND": "lib/init-components.sh", "FORGE": "lib/access-setup.sh"}  # rule files in heredocs
EXTRA = ["skills/token-cost/why.md"]   # no steps of its own
VENDOR = re.compile(r"(?i)\b(claude|anthropic|opus|sonnet|haiku|chatgpt|openai|gpt-\w+|codex|gemini|copilot|llama|mistral|deepseek|qwen)\b")
TOOL = re.compile(r"\b(AskUserQuestion|(Enter|Exit)PlanMode|ToolSearch|SubagentHandback|TodoWrite|NotebookEdit|WebFetch|WebSearch|SendMessage|TaskStop"
                  r"|(Pre|Post)ToolUse|SessionStart|UserPromptSubmit|run_in_background|subagent_type|maxTurns|old_string|new_string"
                  r"|(start|get|list)_sessions?|bind_pr|ccd_\w+|update_plan|wrap_up|read_terminal|CLAUDE\w*)\b"
                  r"|(?<![\w/.~-])/(clear|compact|goal|code-review|config|memory)\b|\bsettings(\.local)?\.json\b"
                  r"|\b(Read|Edit|Write|Bash|Grep|Glob|Agent|Workflow|Explore) (tool|call|agent)s?\b|~/\.(claude|codex|gemini|cursor)\b|\.claude/")
STEP = re.compile(r"^- \*\*([A-Z]+)-(\d+(?:\.\d+)?)\*\*(.*)$")
PARTS = re.compile(r" In: .+?\sDo(?::|, in (?:order|this order):)\s.+?\sCheck: .+", re.S)
REF = re.compile(r"\b(" + "|".join([*FILES, *GENERATED, "TOOL"]) + r")-(\d+(?:\.\d+)?)\b")


def body(text):
    """Text without YAML front matter (that is the AI tool's own config) and without the kit marker comments."""
    return re.sub(r"\A---\n.*?\n---\n", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.S)


def heredocs(text):
    """The Markdown files a script writes (put or cat ... rules/<name>.md <<'EOF'), line numbers kept."""
    keep, on = [], False
    for line in text.split("\n"):
        if on and line == "EOF":
            on = False
        keep.append(line if on else "")
        if re.search(r"rules/\w+\.md <<'EOF'$", line):
            on = True
    return "\n".join(keep)


def main():
    bad, ids, refs = [], {}, []
    texts = {p: (f, body((KIT / f).read_text())) for p, f in FILES.items()}
    texts.update({p: (f, heredocs((KIT / f).read_text())) for p, f in GENERATED.items()})
    scan = {f: t for f, t in texts.values()}
    scan.update({f: (KIT / f).read_text() for f in EXTRA})
    tools = {f"tools/{d.name}/{f.name}": f.read_text() for d in sorted((KIT / "tools").iterdir()) if d.is_dir() for f in sorted(d.glob("*.md"))}

    for f, text in {**scan, **tools}.items():
        fence, lines = False, text.split("\n")
        shape_end = next((i for i, x in enumerate(lines, 1) if x.startswith("## Steps")), 0)
        for n, line in enumerate(lines, 1):
            if line.startswith("```"):
                fence = not fence
            if f in scan:
                for rx, what in ((VENDOR, "AI vendor or product name"), (TOOL, "name only one AI tool has")):
                    for m in rx.finditer(line.replace(".claude/rules/", "")):   # a folder every AI can read
                        bad.append(f"{f}:{n} {what}: {m.group(0).strip()}")
            refs += [(f, n, f"{a}-{b}") for a, b in REF.findall(line)]
            if fence or f in EXTRA or not re.match(r"(-|\*|\d+\.) ", line):
                continue
            m = STEP.match(line)
            if not m:
                if not (f == FILES["REPLY"] and n < shape_end):   # the reply shape and its example are no steps
                    bad.append(f"{f}:{n} a list line that is no step: {line[:60]}")
                continue
            sid, rest = f"{m.group(1)}-{m.group(2)}", m.group(3)
            for more in lines[n:]:   # an indented block belongs to its step
                if more and not more.startswith("  "):
                    break
                rest += "\n" + more
            if sid in ids:
                bad.append(f"{f}:{n} {sid} is also at {ids[sid]}")
            ids[sid] = f"{f}:{n}"
            home = {**FILES, **GENERATED}.get(m.group(1))
            if f in scan and home != f or f in tools and m.group(1) not in ("TOOL", "WORK"):
                bad.append(f"{f}:{n} {sid}: prefix {m.group(1)} belongs to {home}")
            if not PARTS.match(rest) and "<add rules here" not in rest:
                bad.append(f"{f}:{n} {sid} lacks In:, Do: or Check: (in that order)")
    bad += [f"{f}:{n} points to {r}, which no file has" for f, n, r in refs if r not in ids]
    # KIT-3: every TOOLS.md has the same terms
    terms = {f: {r.split("|")[1].strip() for r in re.findall(r"^\| .*$", t.split("## 2.")[0], re.M)} for f, t in tools.items() if f.endswith("/TOOLS.md")}
    every = set().union(*terms.values()) if terms else set()
    bad += [f"{f} lacks the term: {x}" for f, own in terms.items() for x in sorted(every - own)]
    if not terms:
        bad.append("no tools/<ai-tool>/TOOLS.md")
    print("\n".join(bad) if bad else f"{len(ids)} steps in {len(scan) + len(tools)} files, {len(refs)} pointers")
    return 1 if bad else 0


sys.exit(main())
