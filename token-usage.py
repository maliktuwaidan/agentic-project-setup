#!/usr/bin/env python3
"""agent-token-usage: where the tokens went in Claude Code sessions, read from local transcripts.

  agent-token-usage [--days 7] [--project PATH] [--json] [--lessons]   report hot spots
  agent-token-usage --session ID [--json]   one session (and its subagents); ignores --days and --project
  agent-token-usage --weekly        what the timer runs: save a report, add generic cost lessons to the stack inbox
  agent-token-usage --last [--project PATH]   print the newest saved report (for /retro)
  agent-token-usage --enable | --disable | --status   weekly timer (systemd user timer, else cron)

Reads ~/.claude/projects/**/*.jsonl ($CLAUDE_CONFIG_DIR wins). Makes no model call. Rules: token-cost skill.
Saved reports stay on this server; stack inbox entries carry numbers only (no path, command or name).
"""
import argparse, datetime, glob, json, os, re, shutil, statistics, subprocess, sys, time
from collections import Counter, defaultdict

HOME = os.path.expanduser("~")
CLAUDE = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(HOME, ".claude")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "agent-stack/token-usage")
UNITS = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "systemd/user")
INBOX = os.path.join(CLAUDE, "agent-stack/lessons-inbox.md")
SELF = os.path.join(HOME, ".local/bin/agent-token-usage")
TAG = "# agent-token-usage"
AGENT_CAP, CTX_CAP, MAIN_MEDIAN, BIG_READ, HAND_RUNS, SCHEMA_CAP = 40, 150_000, 200_000, 5_000, 10, 10   # MAIN_MEDIAN: decision 76, chats grow to 300k
TRIVIAL = re.compile(r"^(cd|ls|cat|head|tail|wc|grep|rg|find|echo|sed -n|git (status|diff|log|show|add|branch))\b")
SECRET = re.compile(r"(gh[pousr]_|github_pat_|glpat-|xox.-|sk-ant-|AKIA)\S+|\b(\w*(TOKEN|PASSWORD|SECRET|KEY))=\S+", re.I)


def k(n):
    return f"{n / 1e6:.1f}M" if n >= 1e6 else f"{n / 1e3:.0f}k"


def norm_cmd(c):
    c = SECRET.sub(lambda m: (m.group(2) + "=***") if m.group(2) else "***", c.strip().splitlines()[0] if c.strip() else "")
    c = re.sub(r"^(\w+=\S+\s+)+", "", c)
    c = re.sub(r"\b[0-9a-f]{7,40}\b|\b\d+\b", "N", c)
    return re.sub(r"\s+", " ", c)[:80]


def inside(path, root):
    path, root = os.path.realpath(path), os.path.realpath(root)
    return path == root or path.startswith(root + os.sep)


def text_len(content):
    if isinstance(content, str):
        return len(content)
    if isinstance(content, list):
        return sum(len(x.get("text", "")) for x in content if isinstance(x, dict))
    return 0


def read_thread(path):
    """One transcript file -> calls [(context, n_tools)], tool events, cwd, session, is_agent."""
    msgs, order, uses, results = {}, [], [], {}
    cwd = session = None
    agent = "/subagents/" in path or os.path.basename(path).startswith("agent-")
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            cwd = cwd or d.get("cwd")
            session = session or d.get("sessionId")
            agent = agent or bool(d.get("isSidechain"))
            m = d.get("message") or {}
            content = m.get("content") if isinstance(m.get("content"), list) else []
            if d.get("type") == "assistant":
                mid = m.get("id") or d.get("requestId") or d.get("uuid")
                u = m.get("usage") or {}
                ctx = sum(int(u.get(x) or 0) for x in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
                if mid not in msgs:
                    msgs[mid] = [ctx, 0]
                    order.append(mid)
                msgs[mid][0] = max(msgs[mid][0], ctx)
                for b in content:
                    if isinstance(b, dict) and b.get("type") == "tool_use":
                        msgs[mid][1] += 1
                        uses.append((b.get("id"), b.get("name", ""), b.get("input") or {}))
            elif d.get("type") == "user":
                for b in content:
                    if isinstance(b, dict) and b.get("type") == "tool_result":
                        results[b.get("tool_use_id")] = text_len(b.get("content"))
    calls = [tuple(msgs[i]) for i in order if msgs[i][0] > 0]
    return {"calls": calls, "uses": [(n, i, results.get(t, 0)) for t, n, i in uses],
            "cwd": cwd or "", "session": session or os.path.basename(path), "agent": agent}


def collect(days, project, session=None):
    cutoff = time.time() - days * 86400
    files = glob.glob(os.path.join(CLAUDE, "projects", "**", "*.jsonl"), recursive=True)
    if session:  # one session: its file and its subagent files, no age or project filter
        files = [f for f in files if os.path.basename(f) == session + ".jsonl" or f"/{session}/subagents/" in f]
        project, cutoff = None, 0
    threads = [read_thread(f) for f in files if os.path.getmtime(f) >= cutoff]
    if project:
        threads = [t for t in threads if t["cwd"] and inside(t["cwd"], project)]
    return [t for t in threads if t["calls"]]


def analyse(threads):
    main = [t for t in threads if not t["agent"]]
    agents = [t for t in threads if t["agent"]]
    tok = lambda ts: sum(c for t in ts for c, _ in t["calls"])
    over = [t for t in agents if len(t["calls"]) > AGENT_CAP]
    late = sum(c for t in agents for c, _ in t["calls"][AGENT_CAP:])
    ctx_before = [c for t in agents for c, _ in t["calls"][:AGENT_CAP]]
    ctx_after = [c for t in agents for c, _ in t["calls"][AGENT_CAP:]]
    tool_calls = [n for t in agents for _, n in t["calls"] if n]
    whole = repeat = 0
    schema = []
    hand = defaultdict(lambda: [0, set()])
    for t in threads:
        seen, ts = set(), 0
        for name, inp, size in t["uses"]:
            if name == "Read":
                key = (inp.get("file_path"), inp.get("offset"), inp.get("limit"))
                repeat += key in seen
                seen.add(key)
                whole += not inp.get("limit") and size > BIG_READ
            elif name == "Bash":
                c = norm_cmd(str(inp.get("command", "")))
                whole += bool(re.match(r"cat \S+$", c)) and size > BIG_READ
                if c and not TRIVIAL.match(c):
                    hand[(t["cwd"], c)][0] += 1
                    hand[(t["cwd"], c)][1].add(t["session"])
            elif name == "ToolSearch":
                ts += 1
        if not t["agent"]:
            schema.append(ts)
    runs = sorted(((n, len(s), cwd, c) for (cwd, c), (n, s) in hand.items() if n >= HAND_RUNS and len(s) >= 3), reverse=True)
    med = lambda xs: int(statistics.median(xs)) if xs else 0
    return {
        "sessions": len(main), "agents": len(agents), "tokens": tok(threads), "main_tokens": tok(main),
        "main_ctx_median": med([c for t in main for c, _ in t["calls"]]),
        "main_calls_over_cap": sum(1 for t in main for c, _ in t["calls"] if c > CTX_CAP),
        "main_calls": sum(len(t["calls"]) for t in main),
        "agents_over_cap": len(over), "agent_tokens": tok(agents),
        "agents_over_cap_tokens": tok(over), "late_tokens": late,
        "ctx_before_cap": med(ctx_before), "ctx_after_cap": med(ctx_after),
        "one_tool_share": round(100 * sum(1 for n in tool_calls if n == 1) / len(tool_calls)) if tool_calls else 0,
        "whole_reads": whole, "repeat_reads": repeat, "schema_max": max(schema or [0]),
        "hand_runs": [{"count": n, "sessions": s, "project": cwd, "command": c} for n, s, cwd, c in runs[:10]],
        "projects": per_project(threads),
    }


def per_project(threads):
    by = defaultdict(list)
    for t in threads:
        by[t["cwd"] or "?"].append(t)
    rows = []
    for cwd, ts in by.items():
        rows.append({"project": cwd, "sessions": sum(1 for t in ts if not t["agent"]),
                     "tokens": sum(c for t in ts for c, _ in t["calls"]),
                     "agents_over_cap": sum(1 for t in ts if t["agent"] and len(t["calls"]) > AGENT_CAP)})
    return sorted(rows, key=lambda r: -r["tokens"])[:10]


def findings(a):
    """(key, rule section, text, cost line, stack-safe)"""
    out, at = [], a["agent_tokens"] or 1
    if a["agents_over_cap"]:
        out.append(("agents-over-40", "2", f"{a['agents_over_cap']} of {a['agents']} agents ran over {AGENT_CAP} calls",
                    f"{round(100 * a['agents_over_cap_tokens'] / at)}% of agent tokens; {k(a['ctx_after_cap'])} per call after call {AGENT_CAP} vs {k(a['ctx_before_cap'])} before", True))
    if a["main_ctx_median"] > MAIN_MEDIAN:
        out.append(("main-context", "1", f"main session context median {k(a['main_ctx_median'])} per call",
                    f"{a['main_calls_over_cap']} of {a['main_calls']} main calls read over {k(CTX_CAP)}", True))
    if a["one_tool_share"] > 50:
        out.append(("one-tool-calls", "2", f"{a['one_tool_share']}% of agent calls carried one tool call", "each extra call re-reads the context", True))
    if a["whole_reads"] + a["repeat_reads"] > 20:
        out.append(("file-reads", "2", f"{a['whole_reads']} whole-file reads over 5 KB and {a['repeat_reads']} repeat reads",
                    "each stays in the context and is re-read on every later call", True))
    if a["schema_max"] > SCHEMA_CAP:
        out.append(("schema-loads", "1", f"{a['schema_max']} ToolSearch loads in one session", "loaded schemas are re-read on every call", True))
    for r in a["hand_runs"][:3]:
        out.append(("hand-run", "3", f"`{r['command']}` run {r['count']} times in {r['sessions']} sessions in {r['project']}",
                    "one script would replace the hand runs", False))
    return out


def report(a, days, lessons):
    p = [f"agent-token-usage: {days} days, {a['sessions']} sessions, {a['agents']} agents, {k(a['tokens'])} tokens read "
         f"(main {k(a['main_tokens'])}, agents {k(a['agent_tokens'])})"]
    fs = findings(a)
    p += [f"WARN {txt}: {cost} (token-cost skill {sec})" for _, sec, txt, cost, _ in fs] or ["ok: no hot spot over the thresholds"]
    p.append("project | sessions | tokens | agents over 40 calls")
    p += [f"{r['project']} | {r['sessions']} | {k(r['tokens'])} | {r['agents_over_cap']}" for r in a["projects"]]
    if lessons:
        p.append("\nDraft cost lessons (/lesson format; [stack] entries name no project):")
        p += [entry(key, sec, txt, cost, safe) for key, sec, txt, cost, safe in fs]
    return "\n".join(p)


def entry(key, sec, txt, cost, safe):
    rule = {"1": "start fresh or hand the step to one agent (token-cost 1)", "2": "split and brief agents as token-cost 2 says",
            "3": "write one script for it (token-cost 3)"}[sec]
    return (f"- {datetime.date.today()} | cost | token-usage {key}{'' if safe else ' [project]'}\n"
            f"  What: {txt} (agent-token-usage).\n  Cost: {cost}\n  Rule: {rule}; rule already followed: tighten it.")


def weekly(a, days):
    os.makedirs(STATE, exist_ok=True)
    path = os.path.join(STATE, f"{datetime.date.today()}.md")
    with open(path, "w") as fh:
        fh.write(report(a, days, True) + "\n")
    with open(path[:-3] + ".json", "w") as fh:
        json.dump(dict(a, days=days), fh)
    for old in sorted(glob.glob(os.path.join(STATE, "*.md")))[:-8]:
        os.remove(old)
        os.path.exists(old[:-3] + ".json") and os.remove(old[:-3] + ".json")
    if not os.path.exists(INBOX):
        return path
    text = open(INBOX).read()
    today = str(datetime.date.today())
    for key, sec, txt, cost, safe in findings(a):
        if not safe:
            continue  # project findings stay in the saved report: /retro in that repo offers them
        m = re.search(rf"^- .*\| cost \| token-usage {key}\n  What: .*$", text, re.M)
        if m:
            text = text[:m.end()] + f" (seen again {today})" + text[m.end():]
        else:
            text = text.rstrip("\n") + "\n" + entry(key, sec, txt, cost, safe) + "\n"
    with open(INBOX, "w") as fh:
        fh.write(text)
    return path


def scheduler():
    s = os.environ.get("AGENT_TOKEN_USAGE_SCHEDULER")
    if s:
        return s
    if shutil.which("systemctl") and subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True).returncode == 0:
        return "systemd"
    return "cron" if shutil.which("crontab") else "none"


def crontab(lines=None):
    if lines is None:
        r = subprocess.run(["crontab", "-l"], capture_output=True, text=True)
        return r.stdout.splitlines() if r.returncode == 0 else []
    subprocess.run(["crontab", "-"], input="".join(x + "\n" for x in lines), text=True, check=True)


def timer(action):
    unit = os.path.join(UNITS, "agent-token-usage")
    on = "systemd" if os.path.exists(unit + ".timer") else "cron" if shutil.which("crontab") and any(TAG in x for x in crontab()) else ""
    if action == "status":
        last = sorted(glob.glob(os.path.join(STATE, "*.md")))
        print(f"token report: {on or 'off'}\nlast report: {last[-1] if last else 'none'}")
        return 0
    if on == "systemd" and action in ("disable", "enable"):
        subprocess.run(["systemctl", "--user", "disable", "--now", "agent-token-usage.timer"], capture_output=True)
        for ext in (".timer", ".service"):
            os.path.exists(unit + ext) and os.remove(unit + ext)
    if on == "cron":
        crontab([x for x in crontab() if TAG not in x])
    if action == "refresh":
        return timer("enable") if on else 0
    if action == "disable":
        print("token report off")
        return 0
    s = scheduler()
    if s == "systemd":
        os.makedirs(UNITS, exist_ok=True)
        open(unit + ".service", "w").write(f"[Unit]\nDescription=Weekly agent-token-usage report\n\n[Service]\nType=oneshot\nExecStart={SELF} --weekly\nNice=10\n")
        open(unit + ".timer", "w").write("[Unit]\nDescription=Weekly agent-token-usage report\n\n[Timer]\nOnCalendar=Mon *-*-* 04:30:00\n"
                                         "RandomizedDelaySec=1h\nPersistent=true\n\n[Install]\nWantedBy=timers.target\n")
        if not os.environ.get("AGENT_TOKEN_USAGE_SCHEDULER"):
            subprocess.run(["systemctl", "--user", "daemon-reload"], check=False)
            subprocess.run(["systemctl", "--user", "enable", "--now", "agent-token-usage.timer"], capture_output=True, check=False)
    elif s == "cron":
        crontab(crontab() + [f"{sum(map(ord, os.uname().nodename)) % 60} 4 * * 1 {SELF} --weekly >/dev/null 2>&1 {TAG}"])
    else:
        print("agent-token-usage: no systemd user session and no crontab: run --weekly by hand", file=sys.stderr)
        return 1
    print(f"token report on: {s}, weekly on Monday")
    return 0


def main():
    ap = argparse.ArgumentParser(prog="agent-token-usage", description=__doc__.split("\n")[0])
    ap.add_argument("--days", type=int, default=7)
    ap.add_argument("--project")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--session")
    ap.add_argument("--lessons", action="store_true")
    g = ap.add_mutually_exclusive_group()
    for f in ("weekly", "last", "enable", "disable", "status", "refresh"):
        g.add_argument("--" + f, action="store_true")
    o = ap.parse_args()
    for f in ("enable", "disable", "status", "refresh"):
        if getattr(o, f):
            return timer(f)
    if o.last:
        last = sorted(glob.glob(os.path.join(STATE, "*.md")))
        if not last:
            print("no saved report yet (agent-token-usage --weekly)")
            return 0
        if not o.project:
            print(f"{last[-1]}\n" + open(last[-1]).read())
            return 0
        a = json.load(open(last[-1][:-3] + ".json"))  # one repo: its hand runs and table row only
        a["hand_runs"] = [r for r in a["hand_runs"] if inside(r["project"], o.project)]
        a["projects"] = [r for r in a["projects"] if r["project"] != "?" and inside(r["project"], o.project)]
        print(f"{last[-1]} (hand runs and table: only {o.project})\n" + report(a, a.get("days", 7), True))
        return 0
    threads = collect(o.days, None if o.weekly else o.project, o.session)
    if o.session and not threads:
        print(f"agent-token-usage: no session {o.session} with API calls under {CLAUDE}/projects", file=sys.stderr)
        return 1
    a = analyse(threads)
    if o.weekly:
        print(weekly(a, o.days))
    elif o.json:
        print(json.dumps(a, indent=1))
    else:
        print(report(a, o.days, o.lessons))
    return 0


if __name__ == "__main__":
    sys.exit(main())
