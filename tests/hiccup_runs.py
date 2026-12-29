"""Synthetic transcripts for tests/hiccups-part2.sh: background-run notices and calls with no auto-mode verdict; the cases of part 3."""
import json, os, sys, time
from hiccup_fixtures import S


def runs(P, A, B0, live):
    """Background-run notices (C2) and calls the auto mode gave no verdict (nothing)."""
    def note(status, summary, tail=""):
        return (f"<task-notification>\n<task-id>b1</task-id>\n<tool-use-id>t1</tool-use-id>\n<output-file>/tmp/b1.output</output-file>\n"
                f"<status>{status}</status>\n<summary>{summary}</summary>\n{tail}</task-notification>")
    bad, app = note("failed", 'Background command "x" failed with exit code 1'), {"kind": "task-notification"}
    def one(sid, *recs):
        w = S(sid, A, B0); w.prompt("go")
        for d in recs:
            w.rec(d)
        w.say("ok"); w.save(f"{P}/-a/{sid}.jsonl")
    user = lambda text, origin=None: dict({"type": "user", "message": {"role": "user", "content": text}}, **({"origin": origin} if origin else {}))
    one("bg1", user(bad, app))
    one("bg2", {"type": "attachment", "attachment": {"type": "queued_command", "commandMode": "task-notification", "origin": app, "prompt": bad}})
    one("bg3", user(note("completed", 'Background command "x" completed (exit code 0)'), app))
    one("bg4", user(bad, {"kind": "human"}), user(bad), user("why does it say <status>failed</status>?", {"kind": "human"}))
    one("bg5", user(note("completed", 'Agent "x" finished', "<result>the notice had <status>failed</status></result>\n"), app))
    no = ("The server-side auto mode classifier gave no verdict for Bash: another call in this response was changed after auto mode reviewed it, "
          "or could not be confirmed unchanged, so this call's review no longer applies. This is not a judgment that the action is unsafe.")
    for sid, real in (("unj1", False), ("unj2", True)):
        w = S(sid, A, B0); w.prompt("go")
        edit = lambda f: w.call("Edit", {"file_path": f"{A}/{f}", "old_string": "a", "new_string": "b"})
        check = lambda c, res=no, err=True: w.call("Bash", {"command": c}, res, err)
        edit("a.py")                                                   # C5: an early edit
        for i in range(3):                                             # A1, C2; C1 and C3: edits after an unjudged check
            check(f"pytest -k {i}"); edit("a.py"); edit("tests/test_a.py")
        if real:
            for i in range(3):
                check(f"npm test -- {i}", f"Exit code 1\nFAIL {i}")
        check("npm test", "ok", False); w.say("done"); w.save(f"{P}/-a/{sid}.jsonl")
    # A6: two calls in one response, the first really denied, the second with no verdict; one hook event, with or without its call id
    deny = "Permission for this action has been denied by the auto mode classifier. Reason: not asked for."
    os.makedirs(live, exist_ok=True)
    for sid, results, own in (("den1", (deny, no), None), ("den2", (deny, no), 0), ("den3", (deny, no), 1), ("den4", (no,), None)):
        w = S(sid, A, B0); w.prompt("go"); ids = [f"t{sid}{i}" for i in range(len(results))]
        w.rec({"type": "assistant", "message": {"id": f"m{sid}", "content": [
            {"type": "tool_use", "id": t, "name": "Bash", "input": {"command": f"rm -r {t}"}} for t in ids]}})
        for t, res in zip(ids, results):
            w.rec({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": t, "content": res, "is_error": True}]}}, 1)
        event = {"hook_event_name": "PermissionDenied", "tool_name": "Bash", "reason": "not asked for", "ts": w.t - 1}
        if own is not None:
            event["tool_use_id"] = ids[own]
        w.say("done"); w.save(f"{P}/-a/{sid}.jsonl")
        with open(f"{live}/{sid}.jsonl", "w") as fh:
            fh.write(json.dumps(event) + "\n")


# tests/hiccups-part3.sh runs this file: each case below is one session, analysed at once; it prints "same" or "want ..., got ...", a tab, the case
def found(calls, joined=False, t0=None):
    """Findings by trigger. A call: (command, result, failed[, text said before it[, more input; "tool" and "wait" are not input]])."""
    from hiccup_rules import analyse
    w = S("one", "/srv/x", t0 or time.time() - 7200); w.prompt("go")
    for cmd, res, err, *rest in calls:
        inp = dict(rest[1] if rest[1:] else {}, **({"command": cmd} if cmd else {}))
        if rest and rest[0]:
            w.say(rest[0])
        w.call(inp.pop("tool", "Bash"), inp, res, err, inp.pop("wait", 10))
        if joined:   # text and call in one message
            w.lines[-2]["message"]["id"] = w.lines[-3]["message"]["id"]
    w.say("ok"); w.save(sys.argv[1])
    return {x["id"]: x for x in analyse(sys.argv[1])["findings"]}


def same(good, got, what):
    print("same" if good else f"got {got}", " ".join(what.split()), sep="\t")


def want(tid, r, what, calls, **kw):
    got = "y" if tid in found(calls, **kw) else "n"
    same(got == r, got, f"{tid} {r}: {what}")


def false_hits():
    bad = "Exit code 1\nFAIL a"
    for r, said in (("n", "Red run: the new cases come first."), ("n", "These must fail on the old code"), ("n", "I expect it to fail."), ("n", "Now the mutant"), ("n", "All should now go red"),
                    ("y", "The test failed, I look again."), ("y", "This should not fail now."), ("y", "It must no longer fail"), ("y", "No case should fail"), ("y", "I don't expect it to fail"),
                    ("y", "The script must fail when the log is missing."), ("y", "The red run is done, now all must pass"), ("y", "It passes on the old code"),
                    # only the last sentence counts, and only when all of it announces this run
                    ("y", "The mutant is reverted. Now the full suite:"), ("y", "The mutant survives, so I added a case. Run the suite:"), ("y", "Two mutants, both caught. Now the real suite:"),
                    ("y", "Let me see which tests fail first."), ("y", "CI had a red run, I reproduce it here."), ("y", "Bad input must fail. Now the suite:"), ("y", "Fix written after the red step. Full suite:"),
                    ("y", "The mutant is back out, so the whole suite:"), ("y", "The full suite first, then the mutant."), ("y", "When the log is gone, this must fail"), ("y", "Later I add a mutant that must fail."),
                    ("y", "I expected it to fail, let me look"), ("y", "This is not the red step"), ("y", "The parser gets three bad lines. All must fail."), ("y", "The red run?"),
                    ("y", "Red first, now the whole suite:"), ("y", "Now the mutant, then the rest:"),
                    ("n", "The parser is fixed. Now the **red run**:"), ("n", "Now the new tests on the old code:"), ("n", "Three new cases, they should fail before the fix:"), ("n", "Run mutant 3:")):
        want("C2", r, said, [("npm test", bad, True, said)] * 2)
    want("C2", "n", "text in the message of the call", [("npm test", bad, True, "The red step")] * 2, joined=True)
    want("C2", "n", "announced in the description", [("npm test", bad, True, "", {"description": "New test, expected to fail"})] * 2)
    for r, d in (("n", "Run the parser suite (expected to fail)"), ("n", "Run both suites on the old code, must fail first"), ("n", "Run the parser suite expecting red"), ("n", "Run the new tests to see them fail first"), ("y", "Run the tests to see if they fail"),("y", "Check that bad input must fail"),
                 ("y", "Run the suite, not expected to fail"), ("y", "Run the suite that was expected to fail"), ("y", "Expected to fail when the log is gone"), ("y", "Restore the mutant, run the suite"), ("y", "Run the suite after the red step")):
        want("C2", r, "description: " + d, [("npm test", bad, True, "", {"description": d})] * 2)
    want("C2", "y", "another call after the announcement", [("ls", "a", False, "The red step"), ("npm test", bad, True), ("npm test", bad, True)])
    for r, cmd in (("n", "cd /srv/x && git log --oneline | grep 'a; npm test'"), ("n", "D=tests; cat $D/a.sh 2>&1; git -C /srv/x status"), ("n", "ls tests; echo \"n: $(grep -c 'a|b' f)\""),
                   ("n", "cat <<'EOF'\nnpm test\nEOF\nls tests"), ("n", "gh pr view 7 --json checks | jq .test"), ("y", "cat a; npm test"), ("y", "ls tests & npm test"), ("y", "echo \"$(npm test)\""),
                   ("y", "cat <(npm test)"), ("y", "git diff --check"), ("y", "rtk test npm test"), ("y", "sed -n -i 1p tests/a"), ("y", "echo 'x' |\nnpm test"),
                   ("y", "cd /srv/test; gh pr checks 7"), ("y", "cd /srv/test; gh run view 7 --exit-status"),   # red CI
                   # a comment ends at its line, whatever quote is in it; a # in a word or in quotes starts none; a quote that never closes: not judged
                   ("y", "cd /srv/x\n# what's here\nnpm test\ngit log --format='%h'"), ("y", "cd /srv/x;# it's\nnpm test\necho 'a'"), ("y", "echo it\\'s; npm test; echo 'a'"), ("y", "cat a#b; npm test"),
                   ("y", "echo 'a # b'; npm test"), ("y", "echo \"a # b\"; npm test"), ("n", "ls tests # npm test isn't run"), ("n", "grep 'it # is' tests/a"), ("y", "cat tests/a; echo \"it's"), ("y", "ls tests 'a"),
                   # its exit code is a check, or it writes
                   ("y", "gh pr view 7 --json checks | jq -e .test"), ("y", "[ \"$(cat tests/rc)\" = 0 ]"), ("y", "test -s tests/a"), ("y", "git diff --quiet tests"), ("y", "sort -o tests/a b"), ("y", "cat a > tests/b"),
                   ("n", "grep a tests/b 2>/dev/null >&2 | jq -r .e")):
        want("C2", r, cmd, [(cmd, bad, True)] * 2)
    for r, cmd, said in (("y", "npm test | tail -3", ""), ("n", "npm test | tail -3", "Expected to fail:"), ("n", "git log | head -3", ""), ("y", "gh pr checks 7 | head -3", ""), ("y", "git log; npm test | head -3", "")):
        want("A13", r, f"{cmd} {said}", [(cmd, "error: x", False, said)])
    for r, f in (("y", "/srv/x/a.py"), ("y", "/home/u/scratch-tools-x/a.py"), ("y", "/home/u/from-scratch/a.py"), ("n", "/home/u/scratchpad/a.py"), ("n", "/tmp/w/a.py"),
                 ("y", "/home/u/scratch/app/src/a.py"), ("n", "/tmp/w/scratch/a.py")):
        want("C6", r, f, [("", "ok", False, "", {"tool": "Write", "file_path": f})])
    pr, url = "gh pr create --fill", "https://git.example.com/%s/pull/%d"
    for r, what, a, b in (("y", "one repository", (pr, url % ("o/a", 1)), (pr, url % ("o/a", 2))), ("n", "two repositories", (pr, url % ("o/a", 1)), (pr, url % ("o/b", 1))),
                          ("n", "two by --repo and -R", (pr + " --repo o/a", "ok"), (pr + " -R o/b", "ok")), ("y", "one by address and by -R", (pr, url % ("o/a", 1)), (pr + " -R o/a", "ok")),
                          ("y", "both unknown", (pr, "ok"), (pr, "ok")), ("y", "an address, then none", (pr, url % ("o/a", 1)), (pr, "ok")), ("n", "a try that failed behind a pipe, then an address",(pr, "ok"), (pr, url % ("o/a", 1))),
                          ("y", "an address, then -R with a variable", (pr, url % ("o/a", 1)), (pr + ' -R "$R"', "ok"))):
        want("C12", r, what, [(*a, False), (*b, False)])
    want("C12", "n", "an address, and a try that failed", [(pr, "Exit code 1\nno commits", True), (pr, url % ("o/a", 1), False)])


def queue_wait():
    base, log = int(time.time()) - 9000, os.path.join(os.environ["XDG_STATE_HOME"], "agent-stack", "cpu-holds.log")
    cmd, lines = "cd /srv/x && make", ["", "no log line", "12 x Bash cd started", "\x00\xff 1 Bash cd started", "9" * 30 + " 1 Bash cd started"]
    plain, told = "218 s ", "218 s, 215 s of it in the start queue: "
    cases = (("a wait that fits", cmd, "Bash cd", 1, 215, told), ("a wait of a command with no program word", "F=1 make", "Bash -", 1, 215, told), ("another tool", cmd, "Agent cd", 1, 215, plain),
             ("another program", cmd, "Bash make", 1, 215, plain), ("a wait that began a minute later", cmd, "Bash cd", 60, 100, plain), ("a wait that ended after the result", cmd, "Bash cd", 1, 300, plain),
             ("two waits that fit", cmd, "Bash cd", 1, 215, plain))
    lines.append(f"{base + 6000 + 20 + 3 + 100} 100 Bash cd started")   # another call's, in the last case
    for i, (_, _, who, began, secs, _) in enumerate(cases):   # the call starts 20 s after t0
        lines.append(f"{base + 1000 * i + 20 + began + secs} {secs} {who} started")
    os.makedirs(os.path.dirname(log), exist_ok=True)
    with open(log, "w", encoding="latin-1") as fh:
        fh.write("\n".join(lines) + "\n")
    for i, (what, cmd, _, _, _, text) in enumerate(cases):
        got = found([(cmd, "ok", False, "", {"wait": 218})], t0=base + 1000 * i)["A8"]["evidence"][0]["text"]
        same(got == text + cmd, got, f"A8 evidence: {what}")


def hidden():
    commit = ("git add tests/a && git commit -qF /tmp/m", "ok", False)
    bash, both = "bash: line 3: bc: command not found", "npm test; echo rc=$?; diff a b; echo rc=$?"
    for r, cmd, res in (("y", "echo 1 | bc; npm run x", bash + "\nok"), ("y", "make x", "/bin/bash: bc: command not found"), ("y", "make x", "a\nzsh: command not found: bc"), ("y", "make x", "(eval):1: command not found: bc"),
                        ("y", "make x", "./run.sh: line 12: bc: command not found"), ("y", "make far", "x\n" * 3000 + bash), ("n", "make x", "a.log:3: " + bash), ("n", "make x", "the error command not found"),
                        ("n", "cat run.log", bash), ("n", "git show HEAD:run.log | head -5; echo rc=$?", "rc=1"),
                        ("y", "npm test; echo rc=$?", "FAIL\nrc=2"), ("y", "npm test; rc=$?; echo \"exit code: $rc\"", "exit code: 1"), ("y", "npm test | tail -1; printf 'rc=%s\\n' \"${PIPESTATUS[0]}\"", "rc=1"),
                        ("n", "npm test; echo rc=$?", "rc=0"), ("n", "npm test", "rc=1"), ("n", "npm ci; diff a b; echo rc=$?", "rc=1"), ("y", "npm ci; git diff --check; echo rc=$?", "rc=2"),
                        ("n", "npm ci; grep -E 'a|b' f 2>&1; r=$?; echo \"rc=$r\"", "rc=1"), ("y", both, "rc=1\nrc=1"), ("n", both, "rc=0\nrc=1"), ("y", "grep a f; npm test; echo rc=$?", "rc=1")):
        want("A17", r, f"{cmd} -> {res[-40:]}", [(cmd, res, False)] + ([] if "found" in res else [commit]))
    want("A17", "n", "a call that failed", [("make x", bash, True)])
    want("A17", "n", "announced", [("npm test; echo rc=$?", "rc=1", False, "Expected to fail:"), commit])
    # a printed code of a check counts when it was passed over: a commit, push or pull request before the next check or edit
    lint = 'shellcheck a.sh >/dev/null; echo "shellcheck rc=$?"'
    red, green, edit = (lint, "shellcheck rc=1", False), (lint, "shellcheck rc=0", False), ("", "ok", False, "", {"tool": "Edit", "file_path": "/srv/x/a.sh"})
    note, no = ("", "ok", False, "", {"tool": "Write", "file_path": "/tmp/m"}), "PreToolUse:Bash hook error: use a message file"
    for r, what, *calls in (("y", "then a commit", red, commit), ("n", "an edit, a green check, a commit", red, edit, green, commit), ("n", "the last call", red), ("n", "an edit, then a commit", red, edit, commit),
                            ("n", "a check again, then a commit", red, green, commit), ("n", "a file written by a shell command", red, ("sed -i s/a/b/ a.sh && git commit -qF /tmp/m", "ok", False)),
                            ("n", "check and commit in one call", red, ("npm test && git commit -qF /tmp/m", "ok", False)), ("y", "a look and a message file, then a commit", red, ("git status", "M a", False), note, commit),
                            ("n", "a refused commit", red, ("git commit -m x", no, True)), ("n", "a push as dry run", red, ("git push --dry-run", "ok", False)), ("n", "commit is only text", red, ("echo 'a; git commit'", "ok", False)),
                            ("y", "a push", red, ("git -C /srv/x push origin b", "ok", False)), ("y", "a pull request", red, ("agent-forge pr create --title x", "ok", False)), ("y", "a merge", red, ("gh pr merge 7", "ok", False)),
                            ("y", "a push in the same chain", (lint + "; git push origin b", "shellcheck rc=1", False)), ("y", "other checks and a push in the same chain", (lint + "; npm test; git push origin b", "shellcheck rc=1", False)),
                            ("n", "a push in the chain only when it is 0", ("npm test; rc=$?; echo rc=$rc; [ $rc = 0 ] && git push", "rc=1", False)), ("n", "a push before the check", ("git push; npm test; echo rc=$?", "rc=1", False)),
                            ("y", "a code kept over another command", ("npm test > /tmp/o; rc=$?; tail -3 /tmp/o; echo rc=$rc", "rc=1", False), commit), ("y", "npm audit", ("npm audit; echo rc=$?", "rc=1", False), commit),
                            ("y", "127 without a commit", ("bc x; echo rc=$?", "rc=127", False)), ("y", "126 without a commit", ("bc x; echo rc=$?", "rc=126", False)),
                            ("n", "a probe that is no check", ("curl -s x; echo rc=$?", "rc=7", False), commit), ("n", "a copy of a test", ("cp tests/a b; echo rc=$?", "rc=1", False), commit)):
        want("A17", r, "printed code, " + what, calls)


def cost():
    """The new patterns on 20,000 characters of the shapes that make a pattern quadratic."""
    import hiccup_gaps as hg
    t = time.time()
    for s in ("\\\"", "<<a ", "$(", "$((", "a=b ", "echo ", "://a/", "-R ", "sh: ", "a/", "must ", "\"$(", "; ", "rtk ", "echo rc=$?;", "a: "):
        s = s * (20_000 // len(s)); c = {"input": {"command": s, "description": s}, "res": s[:2000], "cmd": s, "line": 1, "name": "Bash", "err": False}
        hg.real(c, [{"line": 1, "tail": s[-500:], "tool": True}]); hg.repo(c); hg.hidden(c, s); hg.hidden({**c, "input": {"command": "echo rc=$?; " + s[:3900]}}, s); hg.passed(c, "/srv/x"); hg.passed({**c, "input": {"command": s[:3900]}}, "/srv/x")
    same(time.time() - t < 2, f"{time.time() - t:.1f} s", "20,000 characters: no pattern is slow")


if __name__ == "__main__":
    for cases in (false_hits, queue_wait, hidden, cost):
        cases()
