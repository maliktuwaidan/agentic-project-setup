"""Synthetic transcripts for tests/hiccups-part2.sh: background-run notices and calls with no auto-mode verdict."""
import json, os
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
