#!/usr/bin/env python3
"""agent-token-audit: measure what each component puts into Claude Code's context, and enforce budgets.

Usage:
  agent-token-audit                 server (global) audit, plus the repo in the current folder if any
  agent-token-audit --repo PATH     audit that repo too
  agent-token-audit --global        server only, ignore the current folder
  agent-token-audit --json          machine-readable output

It runs each enabled plugin's SessionStart / SubagentStart hook the same way Claude Code does
and measures the text they inject. Token numbers are estimates (characters / 3.6).
Exit code 1 when a budget or a token setting fails.
"""
import json, os, re, subprocess, sys, glob
from pathlib import Path

CHARS_PER_TOKEN = 3.6
BUDGET = {  # estimated tokens; override with AGENT_TOKEN_BUDGET_<NAME>=<int>
    "CORE": 600,          # ~/.claude/CLAUDE.md + RTK.md, loaded by main AND every subagent
    "MAIN_RULES": 2200,   # ~/.claude/agent-stack/MAIN.md, main session only
    "PROJECT": 700,       # <repo>/CLAUDE.md + .claude/rules (no paths:), loaded by main AND every subagent
    "SUBAGENT": 2000,     # everything a general-purpose subagent starts with
    "SESSION_START": 7500,  # everything the main session starts with, before skill descriptions
    "DESCRIPTIONS": 3500,   # skill / agent / command descriptions listed to the main session
}
for k in BUDGET:
    v = os.environ.get(f"AGENT_TOKEN_BUDGET_{k}")
    if v and v.isdigit():
        BUDGET[k] = int(v)

HOME = Path.home()
CLAUDE = Path(os.environ.get("CLAUDE_CONFIG_DIR", HOME / ".claude"))
results = []  # (status, check, detail)


def tok(n_chars):
    return round(n_chars / CHARS_PER_TOKEN)


def add(status, check, detail=""):
    results.append((status, check, detail))


def read(p):
    try:
        return Path(p).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def load_json(p, default):
    try:
        return json.loads(read(p)) if Path(p).is_file() else default
    except ValueError:
        return default


settings = load_json(CLAUDE / "settings.json", {})
env = dict(os.environ)
env.update({k: str(v) for k, v in (settings.get("env") or {}).items()})


def frontmatter(text):
    m = re.match(r"^---\n(.*?)\n---", text, re.S)
    return m.group(1) if m else ""


def description(fm):
    m = re.search(r"^description:\s*(.*?)(?=^[\w-]+:|\Z)", fm, re.S | re.M)
    return m.group(1).strip() if m else ""


def matcher_hits(matcher, value):
    if not matcher or matcher == "*":
        return True
    try:
        return re.search(f"^(?:{matcher})$", value) is not None
    except re.error:
        return matcher == value


def run_hook(cmd, root, payload, cwd):
    e = dict(env)
    e["CLAUDE_PLUGIN_ROOT"] = str(root) if root else ""
    e["CLAUDE_PROJECT_DIR"] = str(cwd)
    try:
        p = subprocess.run(["bash", "-c", cmd], input=json.dumps(payload), capture_output=True,
                           text=True, timeout=60, cwd=cwd, env=e)
    except (subprocess.TimeoutExpired, OSError) as ex:
        add("WARN", "hook not measured", f"{cmd[:60]}...: {ex.__class__.__name__}")
        return ""
    if p.returncode != 0:
        add("WARN", "hook not measured", f"{cmd[:60]}... exit {p.returncode}: {p.stderr.strip()[:120]}")
    out = p.stdout.strip()
    if not out:
        return ""
    try:
        j = json.loads(out)
        ctx = (j.get("hookSpecificOutput") or {}).get("additionalContext") or j.get("additionalContext") or ""
        return ctx if isinstance(ctx, str) else json.dumps(ctx)
    except ValueError:
        return out


def hook_entries(hooks_obj, event, source):
    for entry in (hooks_obj.get("hooks", hooks_obj) or {}).get(event, []) or []:
        if event == "SessionStart" and not matcher_hits(entry.get("matcher", ""), source):
            continue
        for h in entry.get("hooks", []):
            if h.get("type", "command") == "command" and h.get("command"):
                yield h["command"]


def plugin_dirs():
    """name@market -> install dir for each enabled plugin.
    First the paths Claude Code records in plugins/installed_plugins.json (they cover plugins with no
    .claude-plugin/plugin.json, such as ones a marketplace defines inline); then a directory marketplace's
    own folder (read in place: the recorded cache path does not exist); then a search for plugin.json."""
    enabled = [k for k, v in (settings.get("enabledPlugins") or {}).items() if v]
    recorded = {}
    for key, entry in (load_json(CLAUDE / "plugins" / "installed_plugins.json", {}).get("plugins") or {}).items():
        entries = entry if isinstance(entry, list) else [entry]   # v2: a list per plugin, v1: one object
        dirs = [e for e in entries if isinstance(e, dict) and e.get("installPath") and Path(e["installPath"]).is_dir()]
        if dirs:   # the user-scope install wins
            recorded[key] = Path(([e for e in dirs if e.get("scope") == "user"] or dirs)[-1]["installPath"])
    in_place = {}
    for market, m in load_json(CLAUDE / "plugins" / "known_marketplaces.json", {}).items():
        root = Path(m["installLocation"]) if isinstance(m, dict) and m.get("installLocation") else None
        for p in (load_json(root / ".claude-plugin" / "marketplace.json", {}) if root else {}).get("plugins") or []:
            if isinstance(p, dict) and isinstance(p.get("source"), str) and (root / p["source"]).is_dir():
                in_place[f"{p.get('name')}@{market}"] = root / p["source"]   # git or url sources are cached
    found = {}
    for pj in glob.glob(str(CLAUDE / "plugins" / "**" / ".claude-plugin" / "plugin.json"), recursive=True):
        d = Path(pj).parent.parent
        name = load_json(pj, {}).get("name", d.name)
        if name not in found or d.stat().st_mtime > found[name].stat().st_mtime:
            found[name] = d
    return {k: recorded.get(k) or in_place.get(k) or found.get(k.split("@")[0]) for k in enabled}


def plugin_hook_files(d):
    pj = load_json(d / ".claude-plugin" / "plugin.json", {})
    h = pj.get("hooks")
    if isinstance(h, dict):
        return [h]
    files = [h] if isinstance(h, str) else (h or [])
    if not files and (d / "hooks" / "hooks.json").is_file():
        files = ["./hooks/hooks.json"]
    return [load_json(d / f, {}) for f in files]


def descriptions_of(d):
    total, n = 0, 0
    paths = glob.glob(str(d / "skills" / "*" / "SKILL.md")) + glob.glob(str(d / "agents" / "*.md")) + \
        glob.glob(str(d / "commands" / "*.md"))
    for p in paths:
        fm = frontmatter(read(p))
        if re.search(r"^disable-model-invocation:\s*true", fm, re.M):
            continue
        total += len(description(fm)) + len(Path(p).parent.name) + 4
        n += 1
    return total, n


def size_with_imports(path, seen=None):
    """CLAUDE.md size including @path imports (one level deep is what matters here)."""
    seen = seen or set()
    path = Path(path)
    if not path.is_file() or path in seen:
        return 0, []
    seen.add(path)
    text = read(path)
    total, big = len(text), []
    for imp in re.findall(r"^@(\S+)\s*$", text, re.M):
        ip = (path.parent / os.path.expanduser(imp)).resolve() if not imp.startswith("/") else Path(imp)
        n, _ = size_with_imports(ip, seen)
        total += n
        if n > 2000:
            big.append(f"{imp} ({tok(n)} tok)")
    return total, big


def main():
    args = sys.argv[1:]
    as_json = "--json" in args
    repo = None
    if "--global" in args:
        repo = None
    elif "--repo" in args:
        repo = Path(args[args.index("--repo") + 1]).resolve()
    else:
        try:
            top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, timeout=10)
            if top.returncode == 0:
                repo = Path(top.stdout.strip())
        except OSError:
            pass
    cwd = repo or Path.cwd()
    rows = []  # (component, where, est tokens)

    # ---- core rules (main + every subagent) ----
    core_chars, core_big = size_with_imports(CLAUDE / "CLAUDE.md")
    # your own lines outside the kit block (<!-- agent-stack core ... --> to <!-- agent-stack: end -->)
    own_chars = 0
    core_txt = read(CLAUDE / "CLAUDE.md")
    m = re.search(r"^<!-- agent-stack.*?^<!-- agent-stack: end -->\n?", core_txt, re.M | re.S)
    if m:
        own_chars = len(core_txt) - len(m.group(0))
    rows.append(("Global CLAUDE.md + imports", "main + each subagent", tok(core_chars)))
    if own_chars:
        rows.append(("  of which your own lines", "main + each subagent", tok(own_chars)))
    kit_tok = tok(core_chars - own_chars)
    add("PASS" if kit_tok <= BUDGET["CORE"] else "FAIL", "core rules size",
        f"{kit_tok} / {BUDGET['CORE']} tok (paid again by every subagent)")
    if own_chars and tok(core_chars) > BUDGET["CORE"]:
        add("WARN", "core rules with your own lines", f"{tok(core_chars)} / {BUDGET['CORE']} tok: your {tok(own_chars)} tok load in every agent")
    for b in core_big:
        add("FAIL", "large @import in global CLAUDE.md", b)

    # ---- main-session rules via our SessionStart hook ----
    main_md = CLAUDE / "agent-stack" / "MAIN.md"
    user_ss = list(hook_entries(settings.get("hooks") or {}, "SessionStart", "startup"))
    main_chars = 0
    if any("agent-stack/MAIN.md" in c for c in user_ss):
        main_chars = len(read(main_md))
        rows.append(("agent-stack MAIN.md (hook)", "main", tok(main_chars)))
        add("PASS" if tok(main_chars) <= BUDGET["MAIN_RULES"] else "FAIL", "main rules size",
            f"{tok(main_chars)} / {BUDGET['MAIN_RULES']} tok")
        add("PASS" if main_chars < 10000 else "FAIL", "main rules under hook limit",
            f"{main_chars} / 10000 chars (above it Claude Code sends only a preview)")
    else:
        add("FAIL", "main rules hook", "SessionStart hook for ~/.claude/agent-stack/MAIN.md not found")
    if any("agent-stack/MAIN.md" in c for c in hook_entries(settings.get("hooks") or {}, "SessionStart", "resume")):
        add("WARN", "main rules hook on resume", "resume keeps earlier context; matcher should be startup|clear|compact")

    # ---- project CLAUDE.md ----
    proj_chars = 0
    if repo:
        names = ["CLAUDE.md", ".claude/CLAUDE.md", "CLAUDE.local.md"]
        # rules without a paths: front matter load at start like .claude/CLAUDE.md
        rules = repo / ".claude" / "rules"
        if rules.is_dir():
            for f in sorted(rules.rglob("*.md")):
                fm = re.match(r"---\s*\n(.*?)\n---", read(f), re.S)
                if not (fm and re.search(r"^paths\s*:", fm.group(1), re.M)):
                    names.append(str(f.relative_to(repo)))
        for name in names:
            n, big = size_with_imports(repo / name)
            proj_chars += n
            for b in big:
                add("FAIL", f"large @import in {name}", b)
        rows.append(("Project CLAUDE.md + rules", "main + each subagent", tok(proj_chars)))
        add("PASS" if tok(proj_chars) <= BUDGET["PROJECT"] else "FAIL", "project CLAUDE.md size",
            f"{tok(proj_chars)} / {BUDGET['PROJECT']} tok")

    # ---- plugins: SessionStart, SubagentStart, descriptions ----
    start_total = core_chars + main_chars + proj_chars
    sub_total = core_chars + proj_chars
    desc_total = 0
    for key, d in plugin_dirs().items():
        if d is None:
            add("WARN", f"plugin {key}", "enabled but install folder not found; not measured")
            continue
        ss = sa = 0
        for hf in plugin_hook_files(d):
            for c in hook_entries(hf, "SessionStart", "startup"):
                ss += len(run_hook(c, d, {"hook_event_name": "SessionStart", "source": "startup",
                                          "session_id": "agent-token-audit", "cwd": str(cwd)}, cwd))
            for c in hook_entries(hf, "SubagentStart", ""):
                sa += len(run_hook(c, d, {"hook_event_name": "SubagentStart", "session_id": "agent-token-audit",
                                          "agent_id": "audit", "agent_type": "general-purpose", "cwd": str(cwd)}, cwd))
        dc, dn = descriptions_of(d)
        desc_total += dc
        start_total += ss
        sub_total += sa
        if ss:
            rows.append((f"{key} SessionStart", "main", tok(ss)))
        if sa:
            rows.append((f"{key} SubagentStart", "each general-purpose subagent", tok(sa)))
        if dc:
            rows.append((f"{key} descriptions ({dn})", "main", tok(dc)))
    for p in glob.glob(str(CLAUDE / "skills" / "*" / "SKILL.md")) + glob.glob(str(CLAUDE / "agents" / "*.md")):
        fm = frontmatter(read(p))
        name = Path(p).parent.name if p.endswith("SKILL.md") else Path(p).stem  # agents: listed in the Agent tool
        if not re.search(r"^disable-model-invocation:\s*true", fm, re.M):
            desc_total += len(description(fm)) + len(name) + 4
    rows.append(("All descriptions (plugins + ~/.claude/skills and agents)", "main", tok(desc_total)))

    add("PASS" if tok(start_total) <= BUDGET["SESSION_START"] else "FAIL", "main session start (no descriptions)",
        f"{tok(start_total)} / {BUDGET['SESSION_START']} tok")
    add("PASS" if tok(desc_total) <= BUDGET["DESCRIPTIONS"] else "FAIL", "descriptions",
        f"{tok(desc_total)} / {BUDGET['DESCRIPTIONS']} tok")
    add("PASS" if tok(sub_total) <= BUDGET["SUBAGENT"] else "FAIL", "general-purpose subagent start",
        f"{tok(sub_total)} / {BUDGET['SUBAGENT']} tok")

    # ---- token settings ----
    def want(name, ok, detail):
        add("PASS" if ok else "FAIL", name, detail)
    want("ponytail code map off (graphify owns it)", env.get("PONYTAIL_MAP") == "0", "env PONYTAIL_MAP=0")
    want("ponytail quiet startup", env.get("PONYTAIL_QUIET_STARTUP") == "1", "env PONYTAIL_QUIET_STARTUP=1")
    want("ponytail skips read-only subagents", bool(env.get("PONYTAIL_SUBAGENT_MATCHER")),
         "env PONYTAIL_SUBAGENT_MATCHER set")
    cap = env.get("GRAPHIFY_HOOK_NUDGE_CAP", "5")
    want("graphify nudge cap", cap.isdigit() and 0 < int(cap) <= 2, f"env GRAPHIFY_HOOK_NUDGE_CAP={cap} (want 1 or 2)")
    want("MCP tool search on", env.get("ENABLE_TOOL_SEARCH", "").lower() != "false"
         and not env.get("CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS"),
         "ENABLE_TOOL_SEARCH not false, CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS unset (MCP tools stay deferred)")
    want("RTK hook", "rtk hook claude" in json.dumps(settings.get("hooks") or {}), "PreToolUse Bash rewrite present")
    if (CLAUDE / ".i-have-adhd-always").exists():
        add("WARN", "i-have-adhd full mode", "always-on flag injects ~1900 tok each start; compact rules live in MAIN.md")

    # ---- repo settings ----
    if repo:
        state = load_json(repo / ".agent-stack.json", None)
        comps = (state or {}).get("components", {})
        if state is None:
            add("WARN", "repo .agent-stack.json", "missing: run agent-project-init")
        rc = read(repo / ".graphifyrc")
        m = re.search(r"^query_budget\s*=\s*(\d+)", rc, re.M)
        want("graphify query budget", bool(m) and int(m.group(1)) <= 1500,
             f".graphifyrc query_budget={m.group(1) if m else 'unset (2000)'} (want <= 1500)")
        servers = (load_json(repo / ".mcp.json", {}) or {}).get("mcpServers", {}) or {}
        for name, srv in servers.items():
            a = " ".join(srv.get("args", []) or [])
            if "playwright" in a or name == "playwright":
                if state is not None and not comps.get("web"):
                    add("FAIL", "playwright MCP while web is off", "remove it from .mcp.json")
                miss = [f for f in ("--codegen none", "--console-level error", "--isolated") if f not in a]
                want("playwright MCP lean flags", not miss, "missing: " + ", ".join(miss) if miss else "ok")
                vis = "vision" in a
                want("playwright MCP no vision caps", not vis,
                     "--caps vision makes the agent work from screenshots: remove it" if vis else "ok")
                if "--image-responses omit" not in a:
                    br = (repo / ".claude" / "rules" / "browser.md").is_file()
                    want("playwright browser rules", br, ".claude/rules/browser.md (screenshots of the changed element only)"
                         if br else "missing .claude/rules/browser.md: run agent-project-init")
            if "context7" in a or name == "context7":
                if state is not None and not comps.get("context7"):
                    add("FAIL", "context7 MCP while context7 is off", "remove it from .mcp.json")
        lh = read(repo / "lefthook.yml")
        if lh:
            want("lefthook quiet on success", re.search(r"^output:\s*\n\s*-\s*failure", lh, re.M) is not None,
                 "lefthook.yml output: [failure, execution_out]")

    # ---- lessons: never preloaded, inbox kept small ----
    entry = re.compile(r"^- \d{4}-\d{2}-\d{2} \|", re.M)
    limit = int(os.environ.get("AGENT_LESSONS_LIMIT", "15"))
    for label, inbox in (("stack", CLAUDE / "agent-stack" / "lessons-inbox.md"),
                         ("project", (repo / "docs" / "lessons" / "inbox.md") if repo else None)):
        if inbox is None or not inbox.is_file():
            continue
        n = len(entry.findall(read(inbox)))
        add("PASS" if n <= limit else "WARN", f"{label} lessons inbox",
            f"{n} / {limit} entries" + ("" if n <= limit else " : run /retro" + (" then agent-lessons stack-sync" if label == "stack" else "")))
    for f in [CLAUDE / "CLAUDE.md"] + ([repo / "CLAUDE.md", repo / ".claude" / "CLAUDE.md", repo / "CLAUDE.local.md"] if repo else []):
        if re.search(r"^@\S*lessons", read(f), re.M | re.I):
            add("FAIL", "lessons @-imported", f"{f}: lessons are read in /retro only, never preloaded")

    if as_json:
        print(json.dumps({"rows": [{"component": c, "where": w, "tokens_est": t} for c, w, t in rows],
                          "checks": [{"status": s, "check": c, "detail": d} for s, c, d in results]}, indent=1))
    else:
        print(f"{'COMPONENT':52} {'LOADED IN':30} {'EST TOK':>7}")
        for c, w, t in rows:
            print(f"{c[:52]:52} {w[:30]:30} {t:>7}")
        print()
        for s, c, d in results:
            print(f"{s:5} {c}: {d}")
    return 1 if any(s == "FAIL" for s, _, _ in results) else 0


if __name__ == "__main__":
    sys.exit(main())
