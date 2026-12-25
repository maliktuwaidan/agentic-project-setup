"""hiccup_rules: read one Claude Code session (main transcript + subagents) and run the script triggers.

Imported by agent-hiccups. Catalogue and review-only types: ~/.claude/skills/lesson/hiccups.md.
A trigger fires when its count reaches its threshold; override with AGENT_HICCUP_<ID>=<n> (0 turns it off).
"""
import hashlib, json, os, re
import hiccup_more as hm

# id: (default threshold, home G=General P=Specific GP=either, short name)
TRIGGERS = {
    "A1": (3, "GP", "tool errors"), "A2": (3, "GP", "same call fails again"), "A3": (4, "G", "same call, same result"),
    "A4": (6, "G", "ping-pong between two calls"), "A5": (2, "GP", "missing tool or wrong path"),
    "A6": (1, "P", "auth or permission error"), "A7": (1, "G", "API error or rate limit"), "A8": (1, "GP", "slow command (120 s+)"),
    "A9": (3, "G", "polling the same command"), "A10": (1, "G", "network or proxy refusal"), "A11": (1, "G", "hook blocked or broke"),
    "A12": (3, "GP", "syntax or parse errors"), "B1": (1, "G", "auto compaction"), "B2": (1, "G", "context grew 150k+ over start"),
    "C1": (3, "GP", "edit, fail, edit loop"), "C2": (2, "P", "checks failed"), "C3": (1, "G", "test edited after it failed"),
    "C5": (1, "G", "edit before reading, then failures"), "C6": (1, "G", "no check after the last code edit"),
    "C7": (3, "G", "monologue (text turns, no tool)"), "C8": (1, "G", "agent over 40 calls"),
    "D1": (1, "GP", "owner interrupt"), "D2": (1, "GP", "owner correction (confirm in review)"),
    "D3": (1, "GP", "undo or revert"), "D8": (1, "GP", "waited on owner"), "E1": (1, "G", "two agents edited one file"),
    **hm.TRIGGERS,
}
SLOW_S, POLL_S, IDLE_S, CTX_CAP, AGENT_CAP = 120, 600, 300, 150_000, 40
EDIT = {"Edit", "Write", "MultiEdit", "NotebookEdit"}
CHECK = re.compile(r"\b(test|tests|pytest|jest|vitest|mocha|lint|eslint|ruff|mypy|tsc|shellcheck|check|gate|make|cargo|go vet|agent-forge pr)\b")
CODE = re.compile(r"\.(py|sh|js|mjs|ts|tsx|jsx|go|rs|rb|java|kt|php|c|h|cpp|cs|swift|sql|yml|yaml|json|toml)$")
TESTF = re.compile(r"(^|/)(tests?|spec|__tests__)/|(_test|\.test|\.spec|test_)[^/]*$")
OWNER_WAIT = re.compile(r"AskUserQuestion|ExitPlanMode|run_in_terminal|start_session")   # A8: the time is the owner's, not a slow command
EXIT1 = re.compile(r"Exit code 1\b"); QUIET1 = re.compile(r"(^|[|;&(])\s*(rtk\s+)?(e|f|z|ug)?(grep|rg|diff|cmp)\b([^|;&]|>&)*$")   # exit 1 of grep, diff, cmp = no match or a difference, not a failure
HOST_NOTICE = re.compile(r"Not shown: you are a subagent|hook did not respond before its timeout \(host client may be unreachable\)")   # the host app's, not the agent's
R = {k: re.compile(v, re.I) for k, v in {
    "A5": r"command not found|No such file or directory|exit code 127|not recognized as",
    "A6": r"\b(401|403)\b|Permission denied|unauthori[sz]ed|authentication failed|access denied",
    "A10": r"\b407\b|proxy|ECONNREFUSED|ECONNRESET|Could not resolve host|CONNECT tunnel failed|network is unreachable",
    "A11": r"hook (error|failed|blocked)|blocked by hook|PreToolUse:.*(denied|blocked)",
    "A12": r"SyntaxError|syntax error|ParseError|parse error|unexpected token|unterminated|IndentationError",
    "D2": r"^\s*(no\b|nope|wrong|not that|stop\b|wait\b|undo|revert|again\b|still\b)|\b(i said|i told you|you didn'?t|you did not|"
          r"does ?n[o']t work|not working|still broken|that'?s not|why did you|i asked|make it (shorter|concise|simpler)|"
          r"too (long|slow|verbose)|tak(es|ing) (so|too) long)\b",
    "D3": r"\bgit (revert|reset --hard|checkout -- |restore )"}.items()}
SECRET = re.compile(r"(gh[pousr]_|github_pat_|glpat-|xox.-|sk-ant-|AKIA)\S+|\b(\w*(TOKEN|PASSWORD|SECRET|KEY))=\S+", re.I)


def limit(tid):
    v = os.environ.get(f"AGENT_HICCUP_{tid}")
    return int(v) if v and v.isdigit() else TRIGGERS[tid][0]


def clean(s, n=120):
    s = SECRET.sub("[redacted]", " ".join(str(s).split()))
    return s[:n]


ts = hm.ts


def text(c):
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        return " ".join(text(x.get("text") or x.get("content") or "") for x in c if isinstance(x, dict))
    return ""


def read(path):
    """One transcript -> dict with calls, prompts, msgs (ts, ctx, text-only, end of turn), system events, cwd, session."""
    calls, by_id, prompts, msgs, sysev, seen, skip = [], {}, [], [], [], set(), set()
    cwd = sid = None

    def ask(p):   # an owner or system prompt ends the assistant turn before it
        prompts.append(p)
        if msgs:
            msgs[-1]["end"] = True
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if d.get("type") == "derived-from":   # a fork repeats its parent's records: count them once, in the parent
                for s in d.get("sessions") or []:
                    if s.get("via") == "fork" and s.get("id"):
                        skip |= hm.uuids(os.path.join(os.path.dirname(path), s["id"] + ".jsonl"))
                continue
            if d.get("uuid") in skip:
                continue
            cwd, sid = cwd or d.get("cwd"), sid or d.get("sessionId")
            t, m = ts(d.get("timestamp")), d.get("message") or {}
            content = m.get("content")
            if d.get("type") == "assistant":
                mid = m.get("id") or d.get("uuid") or n
                u = m.get("usage") or {}
                ctx = sum(int(u.get(x) or 0) for x in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
                tools = [b for b in content or [] if isinstance(b, dict) and b.get("type") == "tool_use"] if isinstance(content, list) else []
                if mid not in seen:
                    seen.add(mid)
                    msgs.append({"ts": t, "ctx": ctx, "tool": bool(tools), "line": n})
                elif tools:
                    msgs[-1]["tool"] = True
                tx = text([b for b in content if isinstance(b, dict) and b.get("type") == "text"]) if isinstance(content, list) else ""
                if tx:
                    msgs[-1].setdefault("tline", n)   # one message spans records: point at the first one holding its text
                    msgs[-1]["text"] = (msgs[-1].get("text", "") + " " + tx)[:500]
                if d.get("isApiErrorMessage"):
                    sysev.append({"kind": "api_error", "ts": t, "line": n, "text": clean(text(content))})
                for b in tools:
                    if b.get("id") and b["id"] in by_id:   # one call stored twice
                        continue
                    inp = b.get("input") or {}
                    c = {"name": b.get("name", ""), "input": inp, "ts": t, "line": n, "err": False, "res": "", "rts": None,
                         "key": hashlib.sha1((b.get("name", "") + json.dumps(inp, sort_keys=True)).encode()).hexdigest()[:12],
                         "cmd": " ".join(str(inp.get("command", "")).split()), "file": inp.get("file_path") or inp.get("notebook_path") or ""}
                    calls.append(c)
                    by_id[b.get("id")] = c
            elif d.get("type") == "user":
                if isinstance(content, list) and any(isinstance(b, dict) and b.get("type") == "tool_result" for b in content):
                    for b in content:
                        c = by_id.get(b.get("tool_use_id")) if isinstance(b, dict) else None
                        if c:
                            body = text(b.get("content"))
                            c.update(err=bool(b.get("is_error")) and not (c["name"] == "Bash" and EXIT1.match(body) and (QUIET1.search(c["cmd"]) or body.strip() == "Exit code 1" and "grep" in c["cmd"])), rts=t, rline=n, res=body[:2000],
                                     rhash=hashlib.sha1(body.encode(errors="replace")).hexdigest()[:12])
                    tur = d.get("toolUseResult") if isinstance(d.get("toolUseResult"), dict) else {}
                    rest = text([b for b in content if isinstance(b, dict) and b.get("type") == "text"])
                    if tur.get("interrupted") or "[Request interrupted by user" in rest:
                        ask({"ts": t, "line": n, "text": "[Request interrupted by user]"})
                elif not d.get("isMeta") and not d.get("isCompactSummary"):
                    ask({"ts": t, "line": n, "text": text(content)})
            elif d.get("type") == "attachment" and (d.get("attachment") or {}).get("type") == "queued_command":
                ask({"ts": t, "line": n, "text": text(d["attachment"].get("prompt"))})   # sent while the agent was busy
            elif d.get("type") == "call-started" and d.get("toolUseId") in by_id:
                by_id[d["toolUseId"]]["sts"] = t   # A8: the command's own start
            elif d.get("type") == "system":
                st = d.get("subtype") or ""
                meta = d.get("compactMetadata") or {}
                if st == "compact_boundary" and meta.get("trigger") == "auto":
                    sysev.append({"kind": "auto_compact", "ts": t, "line": n, "text": f"preTokens {meta.get('preTokens', '?')}"})
                elif st == "api_error" or d.get("level") == "error" and "api" in st:
                    sysev.append({"kind": "api_error", "ts": t, "line": n, "text": clean(d.get("content") or st)})
                elif st == "stop_hook_summary" and (d.get("hookErrors") or d.get("preventedContinuation")):
                    sysev.append({"kind": "hook", "ts": t, "line": n, "text": clean(d.get("hookErrors") or "prevented continuation")})
    return {"calls": calls, "prompts": prompts, "msgs": msgs, "sys": sysev, "cwd": cwd or "", "session": sid, "path": path}


def hit(out, tid, ev, note="", need=0):
    """ev: list of (ts, line, file label, text). need: a lower count that fires while the threshold is the default."""
    n = limit(tid)
    if not ev or n == 0 or len(ev) < (need if need and n == TRIGGERS[tid][0] else n):
        return
    t = [e[0] for e in ev if e[0]]
    out.append({"id": tid, "name": TRIGGERS[tid][2], "home": TRIGGERS[tid][1], "count": len(ev), "note": note,
                "t0": min(t) if t else None, "t1": max(t) if t else None,
                "evidence": [{"line": e[1], "file": e[2], "text": clean(e[3])} for e in ev[:8]]})


def rules(th, label, out, asks):   # asks: times of the permission prompts
    cs, E = th["calls"], lambda c, s="": (c["ts"], c["line"], label, s or c["cmd"] or c["file"] or c["name"])
    ER = lambda c: (c["ts"], c.get("rline") or c["line"], label, c["res"])   # result text: the line of the result record
    errs = [c for c in cs if c["err"] and "CPU gate: " not in c["res"] and not HOST_NOTICE.search(c["res"])]   # intended waits and host notices
    hit(out, "A1", [ER(c) for c in errs])
    for k in {c["key"] for c in errs}:
        hit(out, "A2", [ER(c) for c in errs if c["key"] == k])
    pairs = {}
    for c in cs:
        if c.get("rhash") and "CPU gate: " not in c["res"]:   # sent again by design (decision 51)
            pairs.setdefault(c["key"] + c["rhash"], []).append(c)
    for v in pairs.values():
        if v[0]["name"] not in EDIT and not v[0]["name"].startswith("mcp__ccd_turn__"):   # task-list advances repeat by design
            hit(out, "A3", [E(c) for c in v])
    run = 0
    for i in range(2, len(cs)):
        run = run + 1 if cs[i]["key"] == cs[i - 2]["key"] and cs[i]["key"] != cs[i - 1]["key"] else 0
        if run + 2 == limit("A4"):
            hit(out, "A4", [E(c) for c in cs[i - run - 1:i + 1]])
    for tid in ("A5", "A6", "A10", "A11", "A12"):
        hit(out, tid, [ER(c) for c in errs if R[tid].search(c["res"]) and not (tid == "A11" and hm.guard_test(c, th["prompts"]))])
    hit(out, "A7", [(e["ts"], e["line"], label, e["text"]) for e in th["sys"] if e["kind"] == "api_error"])
    hit(out, "A8", [E(c, f"{int(hm.ran(c))} s {c['cmd'][:80]}") for c in cs if hm.ran(c) >= SLOW_S and not OWNER_WAIT.search(c["name"]) and not hm.WAIT.match(c["cmd"]) and not hm.asked(c, asks)])
    bash = {}
    for c in cs:   # repeated checks: C1, C2; a background run wakes on its notice, it does not poll
        if c["name"] == "Bash" and c["cmd"] and c["ts"] and not CHECK.search(c["cmd"]) and not c["input"].get("run_in_background"):
            bash.setdefault(c["cmd"], []).append(c)
    for v in bash.values():
        if len(v) >= limit("A9") and v[-1]["ts"] - v[0]["ts"] <= POLL_S:
            hit(out, "A9", [E(c) for c in v])
    hit(out, "A11", [(e["ts"], e["line"], label, e["text"]) for e in th["sys"] if e["kind"] == "hook"])
    hit(out, "B1", [(e["ts"], e["line"], label, e["text"]) for e in th["sys"] if e["kind"] == "auto_compact"])
    start = next((m["ctx"] for m in th["msgs"] if m["ctx"]), 0)   # the startup context is not this session's growth
    hit(out, "B2", [(m["ts"], m["line"], label, f"context {m['ctx']}, start {start}") for m in th["msgs"] if m["ctx"] - start > CTX_CAP][:1])
    checks = [c for c in cs if c["name"] == "Bash" and CHECK.search(c["cmd"])]
    cid = {id(c) for c in checks}
    hit(out, "C2", [E(c, c["res"]) for c in checks if c["err"]])
    loops = {}
    last_fail = coded = False   # coded: code edited since the last green check; without it a test edit is the TDD red step
    for c in cs:
        if c["name"] in EDIT and c["file"]:
            if last_fail:
                loops.setdefault(c["file"], []).append(c)
                if coded and TESTF.search(c["file"]):
                    hit(out, "C3", [E(c)])
            last_fail, coded = False, coded or not TESTF.search(c["file"])
        elif id(c) in cid:
            last_fail, coded = c["err"], coded and c["err"]
    for v in loops.values():
        hit(out, "C1", [E(c) for c in v])
    first = next((i for i, c in enumerate(cs) if c["name"] in EDIT), None)
    if first is not None and first < 3 and any(c["err"] for c in checks):
        hit(out, "C5", [E(cs[first])])
    code = [i for i, c in enumerate(cs) if c["name"] in EDIT and CODE.search(c["file"])]
    if code and not any(id(c) in cid for c in cs[code[-1] + 1:]):
        hit(out, "C6", [E(cs[code[-1]])])
    streak = []
    for i, m in enumerate(th["msgs"]):   # a turn-ending answer is not a monologue, and starts a new count
        streak = [] if m["tool"] or m.get("end") or i == len(th["msgs"]) - 1 else streak + [m]
        if len(streak) == limit("C7"):
            hit(out, "C7", [(x["ts"], x["line"], label, "text turn") for x in streak])


def analyse(main, live=()):
    """All triggers and metrics for one session. live: hook events (dicts) for this session."""
    out, files = [], hm.session_files(main)
    threads = [read(f) for f in files]
    m = threads[0]
    asks = [e["ts"] for e in live if e.get("notification_type") == "permission_prompt" and e.get("ts")]
    for i, th in enumerate(threads):
        rules(th, "main" if i == 0 else os.path.basename(th["path"]), out, asks)
        if i and len(th["msgs"]) > AGENT_CAP:
            hit(out, "C8", [(th["msgs"][0]["ts"] if th["msgs"] else None, 1, os.path.basename(th["path"]), f"{len(th['msgs'])} calls")])
    P = lambda p: (p["ts"], p["line"], "main", p["text"])
    hit(out, "D1", [P(p) for p in m["prompts"] if "[Request interrupted by user" in p["text"]])
    hit(out, "D2", [P(p) for p in m["prompts"][1:] if R["D2"].search(hm.typed(p["text"])) and "[Request interrupted" not in p["text"]
                    and not hm.SYSMSG.search(p["text"]) and not hm.bug_report(p, m["calls"], EDIT)])
    hit(out, "D3", [(c["ts"], c["line"], "main", c["cmd"]) for c in m["calls"] if R["D3"].search(c["cmd"])])
    hit(out, "E1", [(None, 0, ",".join(v), f) for f, v in hm.overlaps(threads, EDIT)])
    hm.rules(threads, hit, out)
    waits = []
    stamps = sorted(x["ts"] for x in m["msgs"] + m["prompts"] if x["ts"])
    for e in live:
        kind = e.get("hook_event_name")
        if kind == "Notification" and e.get("notification_type") in ("permission_prompt", "idle_prompt") and e.get("ts"):
            nxt = next((s for s in stamps if s > e["ts"]), e["ts"])
            waits.append((e["ts"], 0, "hook", f"{e.get('notification_type')} {int(nxt - e['ts'])} s"))
        elif kind == "StopFailure":
            out.append({"id": "A7", "name": TRIGGERS["A7"][2], "home": "G", "count": 1, "note": "hook", "t0": e.get("ts"), "t1": e.get("ts"),
                        "evidence": [{"line": 0, "file": "hook", "text": clean(e.get("error", ""))}]})
        elif kind == "PermissionDenied" and not hm.in_a1(e, threads, out):
            out.append({"id": "A6", "name": TRIGGERS["A6"][2], "home": "P", "count": 1, "note": "hook", "t0": e.get("ts"), "t1": e.get("ts"),
                        "evidence": [{"line": 0, "file": "hook", "text": clean(f"{e.get('tool_name', '')} {e.get('reason', '')}")}]})
    hit(out, "D8", waits)
    return {"session": m["session"] or os.path.basename(main)[:-6], "cwd": m["cwd"], "transcript": main,
            "subagents": len(files) - 1, "metrics": metrics(threads, out), "findings": out}


def metrics(threads, out):
    m = threads[0]
    t = sorted(x["ts"] for x in m["msgs"] + m["prompts"] if x["ts"])
    wall = t[-1] - t[0] if len(t) > 1 else 0
    idle = sum(b - a for a, b in zip(t, t[1:]) if b - a > IDLE_S)
    allmsgs = [x for th in threads for x in th["msgs"]]
    edit = next((c["ts"] for c in m["calls"] if c["name"] in EDIT and c["ts"]), None)
    st = sorted({x["ts"] for x in allmsgs + m["prompts"] if x["ts"]})
    for f in out:
        f["tokens"] = sum(x["ctx"] for x in allmsgs if f["t0"] and x["ts"] and f["t0"] <= x["ts"] <= (f["t1"] or f["t0"]))
        f["seconds"] = int(sum(b - a for a, b in zip(st, st[1:])   # active time only: an idle gap (night, owner away) is not cost
                               if f["t0"] and f["t0"] <= a and b <= (f["t1"] or f["t0"]) and b - a <= IDLE_S))
    return {"wall_s": int(wall), "active_s": int(wall - idle), "calls": len(m["msgs"]), "agent_calls": len(allmsgs) - len(m["msgs"]),
            "tokens": sum(x["ctx"] for x in allmsgs), "first_edit_s": int(edit - t[0]) if edit and t else None,
            "start": t[0] if t else None, "end": t[-1] if t else None}
