"""Synthetic transcripts for tests/hiccups-test.sh: the session writer S, and the false alarms of the 2026-12-18 lessons."""
import datetime, json, os, time


class S:
    def __init__(s, sid, cwd, t0):
        s.sid, s.cwd, s.t, s.lines, s.n = sid, cwd, t0, [], 0
    def iso(s, t):
        return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
    def rec(s, d, dt=10):
        s.t += dt; d.update(sessionId=s.sid, cwd=s.cwd, timestamp=s.iso(s.t), uuid=f"u{s.sid}-{len(s.lines)}"); s.lines.append(d)
    def prompt(s, text):
        s.rec({"type": "user", "message": {"role": "user", "content": text}})
    def say(s, text="x", ctx=20_000, **kw):
        s.n += 1
        s.rec(dict({"type": "assistant", "message": {"id": f"m{s.sid}{s.n}", "content": [{"type": "text", "text": text}],
               "usage": {"input_tokens": 10, "cache_read_input_tokens": ctx}}}, **kw))
    def call(s, name, inp, res="ok", err=False, wait=10, ctx=20_000, start=None):
        s.n += 1; tid = f"t{s.sid}{s.n}"
        s.rec({"type": "assistant", "message": {"id": f"m{s.sid}{s.n}", "content": [{"type": "tool_use", "id": tid, "name": name, "input": inp}],
               "usage": {"input_tokens": 10, "cache_read_input_tokens": ctx}}})
        if start is not None:   # the app's call-started record: the command itself began this many seconds after the call
            s.rec({"type": "call-started", "toolUseId": tid, "name": name}, start)
        s.rec({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": tid, "content": res, "is_error": err}]}}, wait)
    def sys(s, **kw):
        s.rec(dict({"type": "system"}, **kw))
    def save(s, path, age=3600):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        open(path, "w").write("".join(json.dumps(x) + "\n" for x in s.lines))
        os.utime(path, (time.time() - age, time.time() - age))


def holds(P, A, B0):
    for sid, res, err in (("hold1", "PreToolUse:Bash hook error: CPU gate: waited 600 s in the queue, the server is still over a limit.", True),
                          ("hold2", "built", False)):   # A8: a call the CPU gate held, then refused, never ran
        v = S(sid, A, B0 + 4000); v.prompt("build it"); v.call("Bash", {"command": "make slow"}, res, err, wait=600); v.save(f"{P}/-a/{sid}.jsonl")
    v = S("raw1", A, B0 + 4000); v.prompt("push it")   # evidence numbers: a blank and an unparsable line come before the flagged record
    v.call("Bash", {"command": "git push -f"}, "PreToolUse:Bash hook denied: no force push", True); v.save(f"{P}/-a/raw1.jsonl")
    raw = open(f"{P}/-a/raw1.jsonl").read().split("\n"); raw[1:1] = ["", "{not json"]
    open(f"{P}/-a/raw1.jsonl", "w").write("\n".join(raw)); os.utime(f"{P}/-a/raw1.jsonl", (time.time() - 3600, time.time() - 3600))


def relays(P, A, B0):
    note = ('<system-reminder>The session "job" you started (local_1) ended a turn. It said: "waiting"</system-reminder>\n'
            "<side-sessions-event>None of the sessions you started is working now.</side-sessions-event>")
    msg = '<cross-session-message from="local_3">step 2 done</cross-session-message>'
    # E5: 5 relay-only turns; 3 over 200k; 4 under 200k stay quiet; a turn that runs a tool is no relay
    for sid, n, ctx, tool in (("rl1", 5, 20_000, False), ("rl2", 3, 210_000, False), ("rl3", 4, 190_000, False), ("rl4", 6, 210_000, True)):
        v = S(sid, A, B0 + 4000); v.prompt("start the build session"); v.call("Bash", {"command": "pytest -q"}, "3 passed")
        for i in range(n):
            v.prompt(note if i % 2 else msg)
            if tool:
                v.call("Bash", {"command": f"git log -1 --oneline HEAD~{i}"}, "abc", ctx=ctx)
            v.say("Noted, the build session is still running.", ctx=ctx)
        if sid == "rl3":   # a note with typed text behind it is the owner's turn, not a 5th relay
            v.prompt(note + "\nis it still running?"); v.say("Yes.", ctx=ctx)
        v.prompt("thanks, now run the tests"); v.call("Bash", {"command": "pytest -q -x"}, "3 passed", ctx=ctx)   # a later turn's tool call ends no relay turn
        v.save(f"{P}/-a/{sid}.jsonl")
    w = S("w1", A, B0 + 4000); w.prompt("wait for the gate")   # A8: the prescribed wait call and owner waits are no slow command
    w.call("Bash", {"command": "timeout 170 sh -c 'until [ -e gate.log.done ]; do sleep 10; done'"}, "", wait=170)
    w.call("mcp__ccd_session__start_session", {"title": "x"}, "started", wait=377)
    x = S("w2", A, B0 + 4000); x.prompt("build")   # A8: a slow command chained to a wait call still counts
    x.call("Bash", {"command": "timeout 170 sh -c 'until [ -e a.done ]; do sleep 10; done'; make all"}, "built", wait=900); x.save(f"{P}/-a/w2.jsonl")
    w.call("AskUserQuestion", {"questions": []}, "a", wait=600); w.save(f"{P}/-a/w1.jsonl")


def timing(P, A, B0, live):
    """A8 from the command's own start, a hook denial inside A1 counted once, B5 release over 200k context (invented text)."""
    deny = "Permission for this action has been denied by the auto mode classifier. Reason: not asked for."
    for sid, res, err, start, wait in (("t8a", deny, True, None, 312), ("t8b", "CPU gate: waited 600 s in the queue, then ran.\nbuilt", False, None, 640),
                                       ("t8c", "built", False, 300, 5), ("t8d", "built", False, 5, 130)):
        v = S(sid, A, B0); v.prompt("build it"); v.call("Bash", {"command": "make all"}, res, err, wait=wait, start=start); v.save(f"{P}/-a/{sid}.jsonl")
    os.makedirs(live, exist_ok=True)
    for sid, n in (("da1", 2), ("da2", 1)):   # da1: 2 classifier denials and 1 more error fire A1; da2: 1 denial, A6 alone
        v, rows = S(sid, A, B0), []; v.prompt("clean up")
        for i in range(n):
            v.call("Bash", {"command": f"rm -r out{i}"}, deny, True)
            rows.append({"hook_event_name": "PermissionDenied", "tool_name": "Bash", "reason": "not asked for", "ts": v.t - 1})
        if n == 2:
            v.call("Read", {"file_path": f"{A}/gone.md"}, "File does not exist.", True)
        v.save(f"{P}/-a/{sid}.jsonl"); open(f"{live}/{sid}.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in rows))
    # A8: perm1 waited on a permission prompt (D8 has it); perm2 had an idle notice only; perm3 ran 130 s after its prompt was answered
    for sid, kind, start, wait in (("perm1", "permission_prompt", None, 300), ("perm2", "idle_prompt", None, 300), ("perm3", "permission_prompt", 60, 130)):
        v = S(sid, A, B0); v.prompt("read it"); t = v.t + 16   # the call comes 10 s after the prompt, its notice 6 s later
        v.call("Read", {"file_path": "/elsewhere/a.md"}, "text", wait=wait, start=start); v.save(f"{P}/-a/{sid}.jsonl")
        open(f"{live}/{sid}.jsonl", "w").write(json.dumps({"hook_event_name": "Notification", "notification_type": kind, "ts": t}) + "\n")
    v = S("dup1", A, B0); v.prompt("look")   # A9: 2 calls, one stored twice under the same tool_use id, are no 3 polls
    for _ in range(2):
        v.call("Bash", {"command": "git status"}, "clean")
    v.rec(dict(v.lines[-2])); v.save(f"{P}/-a/dup1.jsonl")
    for sid, cmd, ctx in (("rel1", "gh pr checks 7 --watch && gh pr merge 7 --squash", 250_000), ("rel2", "gh pr merge 7 --squash", 150_000),
                          ("rel3", "gh pr view 7; ./deploy.sh --dry-run", 250_000), ("rel4", "git status", 250_000),
                          ("rel5", "git push -u origin main", 233_000), ("rel6", "make deploy", 424_000), ("rel7", "git push origin feat/main-fix", 250_000),
                          # a deploy file that is only named, then ship scripts that run
                          ("nam1", "cat ops/deploy.sh; grep -n x ops/release.sh | head; sed -n 1,9p my-ship.sh", 250_000),
                          ("nam2", "python3 - <<'E'\np = 'ops/deploy.sh'\ngh pr merge\nE\npython3 edit.py ops/deploy.sh", 250_000),
                          ("nam3", "git commit -m 'fix; ./deploy.sh' && bash -n ops/deploy.sh", 250_000),
                          ("shp1", "cd ~ && ~/bin/my-ship.sh 320 --dir ~/x 2>&1 | tail -40", 250_000), ("shp2", "cd x\nbash ops/ship.sh 12", 250_000),
                          ("shp3", "ssh box 'cd x && ./deploy.sh'", 250_000), ("shp4", "A=1 timeout 900 ./my-ship.sh 7 > a.log", 150_000)):
        v = S(sid, A, B0); v.prompt("ship it"); v.call("Bash", {"command": cmd}, "done", ctx=ctx); v.save(f"{P}/-a/{sid}.jsonl")
    for sid, pics in (("img1", "abcd"), ("img2", "aaaa")):   # A3: a look-and-fix loop on one image path; the same image four times
        v = S(sid, A, B0); v.prompt("fix the page")
        for x in pics:
            v.call("Read", {"file_path": f"{A}/shot.png"}, [{"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": x * 40}}])
        v.save(f"{P}/-a/{sid}.jsonl")
    g = S("rel4a", A, B0); g.prompt("land it"); g.call("Bash", {"command": "gh pr merge 7 --squash"}, "merged", ctx=250_000)
    g.save(f"{P}/-a/rel4/subagents/agent-a.jsonl")   # a subagent thread: no B5


def costs(P, A, B0, live):
    """What A11 and D8 cost, and refused checks that never ran. B0 is a whole second: the shown seconds are exact."""
    no = "PreToolUse:Bash hook error: Blocked: not this way"
    def session(sid):
        v = S(sid, A, B0); v.prompt("tidy up"); return v
    sh = lambda v, cmd, res="ok", err=False, **kw: v.call("Bash", {"command": cmd}, res, err, **kw)
    v = session("blk1")   # A11: two refusals far apart, each with its retry (20 s, one message), 20 reads between them
    for k in "ab":
        sh(v, f"tidy {k}", no, True); sh(v, f"tidy -n {k}")
        for i in range(20):
            v.call("Read", {"file_path": f"{A}/{k}{i}.md"}, f"{k}{i}")
    v.save(f"{P}/-a/blk1.jsonl")
    v = session("blk2")   # two refusals in a row, then one good call: the shared 20 s count once
    sh(v, "tidy a", no, True); sh(v, "tidy b", no, True); sh(v, "ls"); v.say("done"); v.save(f"{P}/-a/blk2.jsonl")
    v = session("blk3")   # no good call after it: to the last record, without the night
    sh(v, "tidy a", no, True); v.say("blocked"); v.t += 4000; v.say("still blocked"); v.say("stop"); v.save(f"{P}/-a/blk3.jsonl")
    v = session("blk4")   # a refusal in an agent: its own thread counts, not the calls of the main one
    for i in range(20):
        v.call("Read", {"file_path": f"{A}/m{i}.md"}, f"m{i}")
    v.save(f"{P}/-a/blk4.jsonl")
    g = S("blk4", A, B0); sh(g, "tidy a", no, True); g.say("gave up"); g.save(f"{P}/-a/blk4/subagents/agent-a.jsonl")
    for sid, bad in (("ref1", (no, f"<tool_use_error>{no}</tool_use_error>")), ("ref2", ("FAIL one", "FAIL two"))):   # C2 C3 C5: refused checks, failed checks
        v = session(sid)
        for f, cmd, res in (("export.py", "npm test", bad[0]), ("tests/test_export.py", "npm test -- x", bad[1])):
            v.call("Edit", {"file_path": f"{A}/{f}", "old_string": "a", "new_string": "b"}); sh(v, cmd, res, True)
        v.save(f"{P}/-a/{sid}.jsonl")
    note = lambda t, kind="permission_prompt": json.dumps({"hook_event_name": "Notification", "notification_type": kind, "ts": t}) + "\n"
    for sid, kind in (("own1", "permission_prompt"), ("own2", "idle_prompt")):   # D8: a card open for 2000 s; the same times with an idle notice
        v = session(sid); t = v.t + 16; sh(v, "tidy a", wait=2000); v.say("done"); v.save(f"{P}/-a/{sid}.jsonl")
        open(f"{live}/{sid}.jsonl", "w").write(note(t, kind))
    v, rows = session("own3"), ""   # two cards, 200 s of work between them; the second call ran 90 s after its card
    for start, wait in ((None, 400), (500, 90)):
        rows += note(v.t + 16); sh(v, f"tidy {wait}", wait=wait, start=start)
        for i in range(10):
            v.call("Read", {"file_path": f"{A}/{wait}{i}.md"}, f"{wait}{i}")
    v.save(f"{P}/-a/own3.jsonl"); open(f"{live}/own3.jsonl", "w").write(rows)
    v = session("own4"); t = v.t; v.call("Agent", {"prompt": "tidy"}, "done", wait=900); v.save(f"{P}/-a/own4.jsonl")   # the card of an agent's call
    g = S("own4", A, t + 90); sh(g, "tidy a", wait=500); g.save(f"{P}/-a/own4/subagents/agent-a.jsonl")
    open(f"{live}/own4.jsonl", "w").write(note(t + 106))
    for sid in ("own5", "own6"):   # a command that began before the notice is not the one waiting; own5: an agent's call 20 s before the notice is
        v = session(sid); t = v.t; sh(v, "make all", wait=300, start=1); v.save(f"{P}/-a/{sid}.jsonl")
        open(f"{live}/{sid}.jsonl", "w").write(note(t + 16))
    g = S("own5", A, t - 14); g.call("Read", {"file_path": "/elsewhere/b.md"}, wait=500); g.save(f"{P}/-a/own5/subagents/agent-a.jsonl")
    v = session("own7"); t = v.t + 10   # one message: Agent (900 s, no call-started), then Bash 0.25 s later, its card 498 s
    for tid, name, dt in (("g", "Agent", 10), ("b", "Bash", 0.25)):
        v.rec({"type": "assistant", "message": {"id": "m7", "content": [{"type": "tool_use", "id": tid, "name": name, "input": {"command": "tidy"}}]}}, dt)
    v.rec({"type": "call-started", "toolUseId": "b", "name": "Bash"}, 498)
    for tid, dt in (("b", 30), ("g", 371.75)):
        v.rec({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": tid, "content": "ok"}]}}, dt)
    v.save(f"{P}/-a/own7.jsonl"); open(f"{live}/own7.jsonl", "w").write(note(t + 6))


def alarms(P, A, B0):
    w = S("s8", A, B0 + 4000)                                                                       # false alarms of the 2026-12-18 lessons
    w.prompt("test the wait guard: probe that it denies a loop")
    w.call("Bash", {"command": "echo loop"}, "PreToolUse:Bash hook denied: do not wait", True)        # A11: a denial the request asked for
    w.prompt('<system-reminder>The session "job" you started (local_1) finished a turn. It said: "still broken, wait"</system-reminder>')  # D2: a session note
    w.prompt("<system-reminder>Linked sessions now: a = local_2 (idle). Wait, again.</system-reminder>")                                # D2: hook text
    w.prompt('<cross-session-message from="local_3">no, still broken, again</cross-session-message>')                                  # D2: another session
    w.prompt("Stop hook feedback:\nwait, still failing")                                                                               # D2: hook output
    w.prompt("next: the export button does not work")                                                # D2: a bug report, nothing edited yet
    w.call("Bash", {"command": "npm test -- export"}, "FAIL no test", True)
    w.call("Edit", {"file_path": f"{A}/tests/test_export.py", "old_string": "", "new_string": "t"})  # C3: the TDD red step
    w.call("Bash", {"command": "npm test -- export.1"}, "FAIL export", True)
    w.call("Edit", {"file_path": f"{A}/export.py", "old_string": "a", "new_string": "b"}); w.call("Bash", {"command": "npm test"}, "ok")
    w.save(f"{P}/-a/s8.jsonl")
    for k, t0 in (("1", B0 + 4000), ("2", B0 + 4100)):                                              # E1: both run at once, their edits do not overlap
        g = S("s8", A, t0); g.call("Edit", {"file_path": f"{A}/log.md", "old_string": "a", "new_string": "b"})
        for i in range(12):
            g.call("Read", {"file_path": f"{A}/w{k}{i}.md"}, f"{k}{i}", wait=20)
        g.save(f"{P}/-a/s8/subagents/agent-{k}.jsonl")
    x = S("s9", A, B0 + 4000)                                                                       # the same signs, real this time
    x.prompt("fix the export"); x.call("Bash", {"command": "git push"}, "PreToolUse:Bash hook denied: no push", True)
    x.call("Edit", {"file_path": f"{A}/export.py", "old_string": "a", "new_string": "b"}); x.say("done")
    x.prompt("the export does not work"); x.call("Bash", {"command": "pytest -q"}, "ok")
    x.save(f"{P}/-a/s9.jsonl")
    y = S("rem1", A, B0 + 4000); y.prompt("go")                                                      # D2: a typed correction after a reminder block still counts
    y.prompt("<system-reminder>note</system-reminder>\nno, again the other one"); y.say("ok")
    y.save(f"{P}/-a/rem1.jsonl")
    z = S("probe1", A, B0 + 4000); z.prompt("try the hook"); z.call("Bash", {"command": "cat /root/y"}, "Permission denied", True)
    z.save(f"{P}/-tmp-claude-1000--home-u-0a1b-scratchpad-probe/probe1.jsonl")


def said(P, A, B0):
    """agent-hiccups said: typed prompts (one behind a status note), an app-only message, a question answer, a grant."""
    s = S("e5a1d0c2-said", A, B0)
    s.rec({"type": "custom-title", "customTitle": "Tidy the widget cache\x1b[2J"})
    human = lambda text: s.rec({"type": "user", "message": {"role": "user", "content": text}, "origin": {"kind": "human"}})
    human("rename the widget helper \x1b]0;x\x07" + "y" * 300 + " last word")
    human("<system-reminder>status note words</system-reminder>\nmove the cache to disk")
    human("<system-reminder>only app words here</system-reminder>")
    s.rec({"type": "user", "message": {"role": "user", "content": "background job finished"}, "origin": {"kind": "task-notification"}})
    s.call("AskUserQuestion", {"questions": [{"question": "Which store?", "header": "Store"}]}, 'answered: "Which store?"="Disk"')
    s.lines[-1]["toolUseResult"] = {"questions": [{"question": "Which store?", "header": "Store"}], "answers": {"Which store?": "Disk"}}
    s.call("Bash", {"command": "make tidy"}, "done")
    s.lines[-1]["permissionDecision"] = {"decision": "accept", "source": "user_temporary", "grantScope": "once"}
    s.call("Bash", {"command": "make quiet"}, "done")
    s.lines[-1]["permissionDecision"] = {"decision": "accept", "source": "config", "reasonType": "mode"}
    s.save(f"{P}/-x/e5a1d0c2-said.jsonl")
