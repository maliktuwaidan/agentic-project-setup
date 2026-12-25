#!/usr/bin/env bash
# agent-clean: which sessions may be deleted, what a delete removes, and which branches are merged, left over or
# kept, on synthetic transcripts and real git repos (temp HOME, a stub `claude`).
# Usage: bash tests/clean-test.sh <kit dir>
set -uo pipefail
KIT="$(cd "${1:?kit dir}" && pwd)"
[ -f "$KIT/clean_git.py" ] || { echo "usage: $0 <kit dir>"; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/clean-test.XXXXXX")"; T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.claude/projects/p" "$T/bin"
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" PATH="$T/bin:$PATH" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CONFIG_DIR CLAUDE_CODE_SESSION_ID XDG_CONFIG_HOME
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
has() { if grep -qE -- "$2" <<<"$1"; then ok "$3"; else no "$3 (missing: $2)"; echo "$1" | sed 's/^/       /'; fi; }
yes_() { if "${@:2}" >/dev/null 2>&1; then ok "$1"; else no "$1"; fi; }
not_() { if "${@:2}" >/dev/null 2>&1; then no "$1"; else ok "$1"; fi; }
C() { python3 "$KIT/clean.py" "$@" 2>&1; }
P="$HOME/.claude/projects/p"; R="$T/repo"; LOG="$XDG_STATE_HOME/agent-stack/clean/removed.log"
cat > "$T/bin/claude" <<'S'
#!/bin/sh
case "$1" in
  agents) [ -f "$HOME/agents.json" ] || exit 1; cat "$HOME/agents.json" ;;
  rm) echo "$2" >> "$HOME/rm.log"; [ ! -f "$HOME/rm-refuse" ] || { echo "worktree has unpushed commits"; exit 1; } ;;
esac
S
chmod 755 "$T/bin/claude"; echo '[]' > "$HOME/agents.json"

echo "== repo: one branch per case"
git init -q --bare -b main "$T/origin.git"; git clone -q "$T/origin.git" "$R" 2>/dev/null; cd "$R" || exit 1
git switch -q -c main 2>/dev/null; seq 1 20 > f; git add f; git commit -qm init; git push -q -u origin main; git remote set-head origin main
mk() { git switch -q -c "$1" main; echo "$1" > "${1//\//_}"; git add -A; git commit -qm "$1"; echo two >> "${1//\//_}"; git commit -qam "$1 two"; git push -q -u origin "$1"; git switch -q main; }
for b in feat/squash feat/left feat/drop feat/other feat/dirty feat/remote-ahead feat/wt feat/busy; do mk "$b"; done
for b in feat/squash feat/dirty feat/wt feat/busy; do git merge -q --squash "$b" >/dev/null; git commit -qm "$b (#1)"; done
echo later >> feat_squash; git commit -qam "main edits the same file later"
mk feat/merged; git merge -q --no-ff -m merge feat/merged
git switch -q -c feat/stale main; git push -q origin feat/stale 2>/dev/null; git switch -q main
git merge -q --squash feat/remote-ahead >/dev/null; git commit -qm ra
git switch -q feat/remote-ahead; echo three >> feat_remote-ahead; git commit -qam three; git push -q; git reset -q --hard HEAD~1; git switch -q main
git push -q origin main
git worktree add -q "$T/wt-dirty" feat/dirty; echo x > "$T/wt-dirty/untracked"
git worktree add -q "$T/wt" feat/wt; git worktree add -q "$T/wt-busy" feat/busy
( cd "$T/wt-busy" && exec sleep 300 ) & BUSY=$!
trap 'kill $BUSY 2>/dev/null; rm -rf "$T"' EXIT

git init -q --bare -b main "$T/o2.git"; git clone -q "$T/o2.git" "$T/repo2" 2>/dev/null
( cd "$T/repo2" && git switch -q -c main; git commit -q --allow-empty -m i; git push -q -u origin main; git remote set-head origin main; git branch feat/two; git push -q origin feat/two ) >/dev/null 2>&1
echo "== sessions"
python3 - "$T" <<'PY'
import datetime, json, os, sys, time
T = sys.argv[1]; H = T + "/home"; P = H + "/.claude/projects/p"; R = T + "/repo"; now = time.time()
def tr(sid, rows, age=7200, sub=None):
    for path, rr in ((f"{P}/{sid}.jsonl", rows), (f"{P}/{sid}/subagents/a1.jsonl", sub)):
        if rr is None: continue
        os.makedirs(os.path.dirname(path), exist_ok=True)
        open(path, "w").write("".join(json.dumps(x) + "\n" for x in rr)); os.utime(path, (now - age, now - age))
def b(branch, cwd=R, cmd=None):
    d = {"cwd": cwd, "gitBranch": branch}
    if cmd: d["message"] = {"content": [{"type": "tool_use", "name": "Bash", "input": {"command": cmd}}]}
    return d
tr("sess-done", [b("main"), b("feat/squash"), b("feat/merged"), b("feat/left"), b("feat/drop"), b("feat/remote-ahead"),
   b("main", cmd="git worktree add ../wt feat/wt && git push -u origin HEAD:feat/dirty"), b("main", cmd="git log origin/feat/other"), "junk"],
   sub=[b("feat/busy", T + "/wt-busy"), b("feat/stale")])
for s in ("sess-new", "sess-open", "sess-cur", "sess-grew", "sess-bg", "sess-oldkit", "sess-child", "sess-arch", "sess-desk", "sess-lost", "sess-head", "sess-noapp", "sess-gone", "sess-other"): tr(s, [b("main")])
tr("sess-fresh", [b("main")], age=60)
iso = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
conv = {"type": "user", "timestamp": iso(now - 7200), "cwd": R, "gitBranch": "main", "message": {"role": "user", "content": "hi"}}
tr("sess-book", [conv, {"type": "api-request-route", "timestamp": iso(now - 3000)}, {"type": "cost-state"}])
tr("sess-went", [conv, dict(conv, timestamp=iso(now - 3000))])
tr("sess-agent", [b("main")], sub=[b("main")]); os.utime(f"{P}/sess-agent/subagents/a1.jsonl", (now - 60, now - 60))
tr("sess-other", [b("feat/two", T + "/repo2")]); tr("sess-wt", [b("feat/wt", T + "/wt")]); tr("sess-foreign", [b("main", T)])
for d in ("file-history", "tasks", "session-env"): os.makedirs(f"{H}/.claude/{d}/sess-done")
os.makedirs(f"{P}/memory"); open(f"{P}/memory/MEMORY.md", "w").write("keep")
idx = {}
for s in ("sess-done", "sess-new", "sess-open", "sess-cur", "sess-grew", "sess-bg", "sess-fresh", "sess-wt", "sess-foreign", "sess-oldkit", "sess-child", "sess-agent", "sess-arch", "sess-desk", "sess-lost", "sess-head", "sess-noapp", "sess-gone", "sess-other", "sess-book", "sess-went"):
    idx[s] = {"mtime": os.path.getmtime(f"{P}/{s}.jsonl"), "app": {"sess-arch": "claude-desktop", "sess-desk": "claude-desktop", "sess-lost": "claude-desktop", "sess-head": "sdk-cli", "sess-noapp": ""}.get(s, "cli"),
              "cwd": R, "end": now - 7200, "titles": [s], "audited": s != "sess-new", **({} if s == "sess-oldkit" else {"audited_on": str(datetime.date.today())}),
              "repo": {"sess-wt": T + "/wt", "sess-foreign": T, "sess-gone": T + "/else", "sess-other": T + "/repo2"}.get(s, R)}
for s in ("sess-grew", "sess-book", "sess-went"): idx[s]["mtime"] -= 500
os.makedirs(f"{H}/.local/state/agent-stack/hiccups/repo-x")
json.dump(idx, open(f"{H}/.local/state/agent-stack/hiccups/repo-x/index.json", "w"))
json.dump([{"sessionId": "sess-open", "kind": "interactive", "cwd": R, "pid": 1, "status": "idle"},
           {"sessionId": "sess-bg", "kind": "background", "cwd": R, "id": "bg1", "state": "done"}], open(H + "/agents.json", "w"))
PY
( export CLAUDE_CODE_SESSION_ID=sess-child; exec sleep 300 ) & CHILD=$!
trap 'kill $BUSY $CHILD 2>/dev/null; rm -rf "$T"' EXIT
export CLAUDE_CODE_SESSION_ID=sess-cur
out="$(C sessions)"
has "$out" '^DELETE +sess-done  repo, branches: .*feat/squash' "plan lists the finished session and its branches"
has "$out" '^DELETE +sess-wt ' "a session in a linked worktree outside the repo folder counts"
has "$out" '^KEEP +sess-open  still open' "an idle open session is kept"
has "$out" '^KEEP +sess-cur  this session' "the current session is kept"
has "$out" '^KEEP +sess-grew  changed after' "a session that went on after its audit is kept"
has "$out" '^KEEP +sess-went  changed after' "a new conversation line after the audit: kept"
hasnt "$out" 'sess-book  changed' "only api-request-route/cost-state lines after the audit: not held"
has "$out" '^KEEP +sess-fresh  changed in the last' "a session changed a minute ago is kept"
has "$out" '^DELETE +sess-other  repo2, branches: feat/two' "sessions of every repo are in the plan"
has "$out" '^DELETE +sess-foreign ' "a session outside any git repo can go too"
has "$out" '^KEEP +sess-gone  its folder is gone' "repo folder gone: kept"
if grep -qE 'sess-new' <<<"$out"; then no "not audited session listed"; else ok "not audited sessions are not offered"; fi
if grep -qE 'sess-(other|foreign)' <<<"$(C sessions --project "$R")"; then no "--project leaves other repos out"; else ok "--project leaves other repos out"; fi
has "$out" '^KEEP +sess-head  not in your session list' "claude -p session: not in the list, kept"
has "$out" '^KEEP +sess-noapp  cannot tell' "app unknown: kept"
for s in arch desk lost; do has "$out" "^KEEP +sess-$s  Desktop session: no match" "no Desktop list given: sess-$s kept"; done
python3 - "$T" "$KIT" <<'PY'
import json, sys, time
sys.path.insert(0, sys.argv[2]); import hiccup_list as hl
R, now = sys.argv[1] + "/repo", time.time()
hl.save(json.dumps([{"sessionId": "local_1", "title": "sess-arch", "cwd": R, "isArchived": True, "lastActivityAt": (now - 7200) * 1000},
                    {"sessionId": "local_2", "title": "sess-desk", "cwd": R, "isArchived": False, "lastActivityAt": (now - 7200) * 1000}]))
PY
out="$(C sessions)"
has "$out" '^KEEP +sess-arch  archived in the Desktop app' "archived in Desktop: kept"
has "$out" '^DELETE +sess-desk ' "active in the Desktop list: can be deleted"
has "$out" '^KEEP +sess-child  a program it started' "a program the session started still runs: kept"
has "$out" '^KEEP +sess-agent  changed in the last' "a subagent wrote a minute ago: kept"
has "$(C sessions sess-oldkit)" '^KEEP +sess-oldkit  not audited' "an audit mark with no date (older kit) does not count"
yes_ "a plan deletes nothing" test -f "$P/sess-done.jsonl"
has "$(C sessions --yes)" 'needs the ids' "--yes without ids is refused"
has "$(C sessions '../x' --yes)" 'not a session id' "a path is not a session id"
out="$(C sessions sess-new sess-arch sess-open --yes)"
has "$out" '^KEEP +sess-new  not audited' "not audited: kept"
has "$(C sessions sess-foreign --project "$R" --yes)" '^KEEP +sess-foreign  belongs to another repo' "another repo's session: kept with --project"
yes_ "kept transcripts still there" test -f "$P/sess-new.jsonl" -a -f "$P/sess-foreign.jsonl" -a -f "$P/sess-arch.jsonl" -a -f "$P/sess-open.jsonl"
mv "$HOME/agents.json" "$T/agents.json"; has "$(C sessions sess-done --yes)" 'nothing deleted' "open sessions unknown: refused"
mv "$T/agents.json" "$HOME/agents.json"; yes_ "transcript still there" test -f "$P/sess-done.jsonl"
( exec -a claude python3 -c 'import time; time.sleep(60)' --resume sess-wt ) & RES=$!; sleep 0.5
has "$(C sessions sess-wt --yes)" '^KEEP +sess-wt  still open' "a process that resumed the session: kept"; kill $RES
touch "$HOME/rm-refuse"; has "$(C sessions sess-bg --yes)" 'KEEP +sess-bg  claude rm refused' "claude rm refuses: transcript kept"
rm "$HOME/rm-refuse"; yes_ "bg transcript there" test -f "$P/sess-bg.jsonl"
has "$(C sessions sess-done sess-bg sess-other --yes)" '^DELETED +sess-bg' "finished background session deleted"
yes_ "claude rm got the short id" grep -qx bg1 "$HOME/rm.log"
not_ "transcript deleted" test -e "$P/sess-done.jsonl"; not_ "subagent transcripts deleted" test -e "$P/sess-done"
not_ "file history, tasks and env deleted" ls -d "$HOME"/.claude/{file-history,tasks,session-env}/sess-done
yes_ "auto memory kept" test -f "$P/memory/MEMORY.md"
yes_ "hiccup audit row kept" grep -q sess-done "$XDG_STATE_HOME/agent-stack/hiccups/repo-x/index.json"

echo "== branches"
out="$(C branches)"
has "$out" "^== $T/repo2" "branches: every repo with saved branches"; has "$out" '^MERGED +feat/two ' "also the second repo"
for b in feat/squash feat/merged feat/wt feat/stale; do has "$out" "^MERGED +$b " "$b: merged"; done
has "$out" '^KEEP +feat/dirty  uncommitted' "the plan already says a dirty worktree stays"; has "$out" '^KEEP +feat/busy  a process' "and a busy one"
for b in feat/left feat/drop feat/remote-ahead; do has "$out" "^LEFTOVER +$b  [0-9]+ commit" "$b: left over"; done
if grep -q feat/other <<<"$out"; then no "a branch only read was listed"; else ok "a branch the session only read is not listed"; fi
cp "$XDG_STATE_HOME/agent-stack/clean/branches.json" "$T/saved"; C branches feat/nope >/dev/null
yes_ "a plan does not touch the saved list" cmp "$T/saved" "$XDG_STATE_HOME/agent-stack/clean/branches.json"
yes_ "a plan removes nothing" git rev-parse -q --verify feat/squash
out="$(C branches --yes)"
has "$out" '^REMOVED +feat/squash ' "squash merged branch removed, main edited the file later"
has "$out" '^KEEP +feat/dirty  uncommitted files' "dirty worktree kept"
has "$out" '^KEEP +feat/busy  a process runs' "worktree in use kept"
for b in feat/squash feat/merged feat/wt feat/stale; do
  not_ "$b gone locally" git rev-parse -q --verify "refs/heads/$b"; not_ "$b gone on origin" git -C "$T/origin.git" rev-parse -q --verify "refs/heads/$b"; done
not_ "clean worktree removed" test -d "$T/wt"
for b in feat/left feat/drop feat/remote-ahead feat/dirty feat/busy feat/other; do yes_ "$b kept on origin" git -C "$T/origin.git" rev-parse -q --verify "refs/heads/$b"; done
out="$(C branches)"; has "$out" 'LEFTOVER +feat/left' "kept branches stay on the saved list"
if grep -q feat/squash <<<"$out"; then no "removed branch still listed"; else ok "removed branch left the saved list"; fi
SHA="$(git rev-parse feat/drop)"
has "$(C branches --drop feat/drop)" '^DROP +feat/drop' "--drop without --yes is a plan"
has "$(C branches --drop feat/drop --yes)" '^REMOVED +feat/drop' "--drop removes an unmerged branch"
yes_ "dropped commits kept under a backup ref" test -n "$(git for-each-ref --points-at "$SHA" refs/agent-stack/dropped)"
yes_ "log has the commit" grep -q "dropped.*feat/drop.*$SHA" "$LOG"
has "$(C branches --drop main --yes)" '^KEEP +main  protected' "the default branch cannot be dropped"
git switch -q -c feat/here main
has "$(C branches feat/here --yes)" '^KEEP +feat/here  another open session' "main checkout used by another open session: not switched"
mkdir -p sub; echo "[{\"sessionId\": \"x\", \"cwd\": \"$R/sub\", \"status\": \"idle\"}]" > "$HOME/agents.json"
has "$(C branches feat/here --yes)" '^KEEP +feat/here  another open session' "also when that session sits in a subfolder"
rm "$HOME/agents.json"; has "$(C branches feat/here --yes)" '^KEEP +feat/here  open sessions are unknown' "open sessions unknown: main checkout not switched"
git switch -q feat/left; echo "[{\"sessionId\": \"x\", \"cwd\": \"$R\", \"status\": \"idle\"}]" > "$HOME/agents.json"
has "$(C branches feat/left)" '^KEEP +feat/left  not merged, and another open session' "a leftover another session works on is not offered to land"
echo '[]' > "$HOME/agents.json"; git switch -q feat/here; has "$(C branches feat/here --yes)" '^REMOVED +feat/here' "merged branch of the main checkout removed"
yes_ "main checkout is on main" test "$(git branch --show-current)" = main
git switch -q -c feat/race main; git push -q origin feat/race
cat > "$T/origin.git/hooks/pre-receive" <<'S'
#!/bin/sh
echo refused >&2; exit 1
S
chmod 755 "$T/origin.git/hooks/pre-receive"; git switch -q main
has "$(C branches feat/race --yes)" '^KEEP +feat/race  remote delete refused' "remote refuses: branch kept"
yes_ "local branch kept too" git rev-parse -q --verify refs/heads/feat/race
rm "$T/origin.git/hooks/pre-receive"
mv "$T/origin.git" "$T/away.git"; has "$(C branches feat/left --yes)" 'cannot fetch origin' "no fetch: nothing changed"; mv "$T/away.git" "$T/origin.git"

git switch -q -c feat/base main; git push -q origin feat/base; git switch -q main
cat > "$T/bin/gh" <<'S'
#!/bin/sh
[ "$4" = feat/base ] && echo 12; exit 0
S
cat > "$T/bin/git" <<S
#!/bin/sh
case "\$*" in *"remote get-url"*) echo https://github.com/o/r; exit 0 ;; esac
exec $(command -v git) "\$@"
S
chmod 755 "$T/bin/gh" "$T/bin/git"
has "$(C branches feat/base --yes)" '^KEEP +feat/base  open PR #12 is based on it' "base branch of an open PR: kept"
rm "$T/bin/git" "$T/bin/gh"; hash -r

echo "== kit clone: lessons branches"
printf '# inbox\n' > LESSONS-INBOX.md; git add -A; git commit -qm inbox
git switch -q -c lessons/s-1; printf -- '- a\n  What: one\n' >> LESSONS-INBOX.md; git commit -qam l1
git switch -q -c lessons/s-2 main; printf -- '- b\n  What: two\n' >> LESSONS-INBOX.md; git commit -qam l2
git switch -q main; printf -- '- z\n- a\n  What: one\n  Promoted\n' >> LESSONS-INBOX.md; git commit -qam triage; git push -q origin main
mkdir -p "$HOME/.claude/agent-stack"; echo "$R" > "$HOME/.claude/agent-stack/kit-path"
out="$(C branches)"
has "$out" '^MERGED +lessons/s-1' "lessons branch landed by a triage PR"; has "$out" '^LEFTOVER +lessons/s-2' "lessons branch not landed"

# shellcheck source=clean-part2.sh
. "$KIT/tests/clean-part2.sh"
echo "clean: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
