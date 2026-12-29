"""Find what agent-token-audit measures: file readers, and each enabled plugin's folder, hooks and descriptions; measure the first request of the newest session.
Imported by token-audit.py; bootstrap installs it next to agent-token-audit."""
import glob, json, os, re
from pathlib import Path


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


def frontmatter(text):
    m = re.match(r"^---\n(.*?)\n---", text, re.S)
    return m.group(1) if m else ""


def description(fm):
    m = re.search(r"^description:\s*(.*?)(?=^[\w-]+:|\Z)", fm, re.S | re.M)
    return m.group(1).strip() if m else ""


def first_request(claude, budget):
    """(status, text) for what the newest session transcript really sent first: PASS, WARN over budget, else SKIP."""
    big = []   # (chars, kind) of the context records; other record types are the client's own logs
    try:
        with open(max((claude / "projects").glob("*/*.jsonl"), key=os.path.getmtime), encoding="utf-8", errors="replace") as f:
            for line in f:
                try:
                    r = json.loads(line)
                    kind = r.get("type")
                except (ValueError, AttributeError):   # half-written or not a record
                    continue
                if kind == "assistant":
                    used = r["message"]["usage"]
                    n = sum(used.get(k) or 0 for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
                    if not n:
                        break
                    text = f"{n:,} tok (budget {budget:,}); largest records: " + ", ".join(
                        f"{k} {c:,} chars" for c, k in sorted(big, reverse=True)[:3])
                    if n <= budget:
                        return "PASS", text
                    return "WARN", text + "; switch off unused plugins, skills and connectors"
                if kind in ("attachment", "system", "user"):
                    sub = (r.get("attachment") or {}).get("type") if kind == "attachment" else r.get("subtype")
                    big.append((len(line), f"{kind}/{sub}" if sub else kind))
    except (OSError, ValueError, KeyError, TypeError, AttributeError):   # no transcript, or another record shape
        pass
    return "SKIP", "no session transcript with token usage found"


def plugin_dirs(claude, settings):
    """name@market -> install dir for each enabled plugin.
    First the paths Claude Code records in plugins/installed_plugins.json (they cover plugins with no
    .claude-plugin/plugin.json, such as ones a marketplace defines inline); then the plugin's folder in a
    directory-source marketplace (read in place: its recorded cache path does not exist); then a search for plugin.json."""
    enabled = [k for k, v in (settings.get("enabledPlugins") or {}).items() if v]
    recorded = {}
    for key, entry in (load_json(claude / "plugins" / "installed_plugins.json", {}).get("plugins") or {}).items():
        entries = entry if isinstance(entry, list) else [entry]   # v2: a list per plugin, v1: one object
        dirs = [Path(e["installPath"]) for e in entries if isinstance(e, dict) and e.get("installPath")]
        dirs = [d for d in dirs if d.is_dir()]
        user = [Path(e["installPath"]) for e in entries if isinstance(e, dict) and e.get("scope") == "user"
                and e.get("installPath") and Path(e["installPath"]).is_dir()]
        if user or dirs:
            recorded[key] = (user or dirs)[-1]
    in_place = {}
    for market, m in load_json(claude / "plugins" / "known_marketplaces.json", {}).items():
        if not (isinstance(m, dict) and m.get("installLocation")):
            continue
        root = Path(m["installLocation"])
        for p in load_json(root / ".claude-plugin" / "marketplace.json", {}).get("plugins") or []:
            src = p.get("source") if isinstance(p, dict) else None
            if isinstance(src, str) and (root / src).is_dir():   # a relative folder; git or url sources are cached
                in_place[f"{p.get('name')}@{market}"] = root / src
    found = {}
    for pj in glob.glob(str(claude / "plugins" / "**" / ".claude-plugin" / "plugin.json"), recursive=True):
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


def copied_skills(folders, plugins, tok):
    """Own skills in `folders` with the name of an enabled plugin's skill: (name, warning text with the tokens listed twice).
    Skipped: skills the kit copied (.agent-stack marker) and ones Claude does not list (disable-model-invocation)."""
    def listed(p):
        fm = frontmatter(read(p))
        return None if not fm or re.search(r"^disable-model-invocation:\s*true", fm, re.M) else len(description(fm)) + len(p.parent.name) + 4
    theirs = {p.parent.name: key for key, d in plugins.items() if d for p in d.glob("skills/*/SKILL.md") if listed(p)}
    return [(p.parent.name, f"{p.parent} has the same name as a skill of plugin {theirs[p.parent.name]}: both are listed (about "
             f"{tok(listed(p))} tok more). A copy: move it out of the skills folder; your own version: rename it")
            for where in folders for p in sorted(Path(where).glob("*/SKILL.md"))
            if p.parent.name in theirs and listed(p) and not (p.parent / ".agent-stack").exists()]


def over_detail(text, budget, tok):
    """'N / B tok, over by X; sections: ## H n, ...' so one edit fixes an over-budget file."""
    parts = re.split(r"^(?=## )", text, flags=re.M)
    secs = [(p.split("\n", 1)[0].strip() if p.startswith("## ") else "(top)", tok(len(p))) for p in parts if p]
    n = tok(len(text))
    return f"{n} / {budget} tok, over by {n - budget}; sections: " + ", ".join(f"{h} {t}" for h, t in secs)


def reply_style(claude, settings, repo, budget, tok):
    """(chars sent, status, text) of the reply contract. A repo's own outputStyle beats the user one: replies lose their shape there."""
    on, where = settings.get("outputStyle"), "~/.claude/settings.json"
    for name in ("settings.json", "settings.local.json") if repo else ():
        own = load_json(repo / ".claude" / name, {}).get("outputStyle")
        if own:
            on, where = own, f"{repo}/.claude/{name}"
    text = read(claude / "output-styles" / "agent-stack.md")
    if not text:
        return 0, "FAIL", "output-styles/agent-stack.md not found: run ~/agent-stack/install.sh"
    if on != "agent-stack":
        return 0, "WARN", f"outputStyle is {on or 'not set'} in {where}: replies follow the kit's shape only through MAIN.md section 6"
    if tok(len(text)) > budget:
        return len(text), "FAIL", over_detail(text, budget, tok)
    return len(text), "PASS", f"{tok(len(text))} / {budget} tok, on in {where}"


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
        if n > 2000 and Path(imp).name != "AGENTS.md":   # the rules themselves (decision 65): the PROJECT budget judges them
            big.append(f"{imp} ({round(n / 3.6)} tok)")
    return total, big


def rules_entry(repo):
    """The project rules file that loads at start: CLAUDE.md (in kit repos a link to AGENTS.md), else AGENTS.md itself."""
    return "CLAUDE.md" if (repo / "CLAUDE.md").is_file() else "AGENTS.md"
