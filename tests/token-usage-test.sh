#!/usr/bin/env bash
# agent-token-usage: hot spots from synthetic transcripts, redaction, project filter, weekly report,
# stack-safe inbox entries with "seen again", weekly timer on systemd and cron (temp HOME, stub crontab).
# Usage: bash tests/token-usage-test.sh <kit dir>
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "${1:?kit dir}" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.claude/agent-stack" "$T/stub" "$T/repo-a" "$T/repo-b"
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state"
unset CLAUDE_CONFIG_DIR
printf '# Stack lessons inbox\n\n<!-- entries below -->\n' > "$HOME/.claude/agent-stack/lessons-inbox.md"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "  PASS $*"; }
no() { fail=$((fail + 1)); echo "  FAIL $*"; }
has() { if grep -qF -- "$2" <<<"$1"; then ok "$3"; else no "$3 (missing: $2)"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$1"; then no "$3 (found: $2)"; else ok "$3"; fi; }
U=(python3 "$KIT/token-usage.py")

# transcripts: repo-a has every hot spot, repo-b is small and clean, one old file is ignored
python3 - "$T" <<'EOF'
import json, os, sys, time
T = sys.argv[1]; P = os.path.join(T, "home/.claude/projects")
def w(path, lines):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write("".join(json.dumps(x) + "\n" for x in lines))
def call(i, ctx, tools, sid, cwd, side=False):
    out, res = [], []
    for j, (name, inp) in enumerate(tools or [(None, None)]):
        c = [{"type": "tool_use", "id": f"t{i}-{j}", "name": name, "input": inp}] if name else [{"type": "text", "text": "x"}]
        # one line per content block, same message id: counted once
        out.append({"type": "assistant", "sessionId": sid, "cwd": cwd, "isSidechain": side,
                    "message": {"id": f"m{sid}{i}", "content": c, "usage": {"input_tokens": 10,
                    "cache_creation_input_tokens": 0, "cache_read_input_tokens": ctx - 10}}})
        if name:
            size = 6000 if name == "Read" else 100
            res.append({"type": "user", "sessionId": sid, "cwd": cwd,
                        "message": {"content": [{"type": "tool_result", "tool_use_id": f"t{i}-{j}", "content": "y" * size}]}})
    return out + res
A = os.path.join(T, "repo-a"); B = os.path.join(T, "repo-b")
for s in range(3):
    sid = f"sa{s}"; lines = []
    for i in range(4):
        tools = [("Bash", {"command": "GH_TOKEN=ghp_secretvalue123 gh run list --limit 5"})]
        if s == 0 and i == 0:
            tools = [("ToolSearch", {"query": "x"})] * 12
        lines += call(i, 210_000, tools, sid, A)
    w(f"{P}/-a/{sid}.jsonl", lines)
lines = []
for i in range(45):
    lines += call(i, 50_000 + i * 5_000, [("Read", {"file_path": f"{A}/f{i % 20}.py"})], "sa0", A, True)
w(f"{P}/-a/sa0/subagents/agent-1.jsonl", lines)
w(f"{P}/-b/sb0.jsonl", call(0, 20_000, [("Read", {"file_path": f"{B}/x", "offset": 1, "limit": 20})], "sb0", B))
w(f"{P}/-b/old.jsonl", call(0, 900_000, None, "old", B))
old = time.time() - 30 * 86400
os.utime(f"{P}/-b/old.jsonl", (old, old))
EOF

echo "report"
out="$("${U[@]}" 2>&1)"
has "$out" "4 sessions, 1 agents" "sessions and agents counted, old file ignored"
has "$out" "1 of 1 agents ran over 40 calls" "agent over 40 calls"
has "$out" "main session context median 210k" "main context over 200k"
has "$out" "100% of agent calls carried one tool call" "one-tool calls"
has "$out" "whole-file reads over 5 KB and 25 repeat reads" "whole-file and repeat reads"
has "$out" "12 ToolSearch loads in one session" "schema loads"
has "$out" "run 11 times in 3 sessions" "hand runs across sessions"
has "$out" "\`gh run list --limit N\`" "env prefix dropped, numbers normalized"
hasnt "$out" "ghp_secret" "no token in the report"
j="$("${U[@]}" --json)"
if python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["main_calls"]==13' "$j"; then ok "json, one call per message id"; else no "json main_calls"; fi
out="$("${U[@]}" --project "$T/repo-b")"
has "$out" "ok: no hot spot" "project filter: clean repo"
out="$("${U[@]}" --lessons)"
has "$out" "| cost | token-usage agents-over-40" "draft lesson entry"
has "$out" "token-usage hand-run [project]" "hand run marked project"

echo "session"
python3 - "$T" <<'PY'
import json, os, sys
f = os.path.join(sys.argv[1], "home/.claude/projects/-c/sx.jsonl"); os.makedirs(os.path.dirname(f))
u = {"input_tokens": 10, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 90}
with open(f, "w") as fh:  # 3 records, one message id
    for i in range(3):
        fh.write(json.dumps({"type": "assistant", "sessionId": "sx", "cwd": "/nowhere", "message": {"id": "mx", "content": [{"type": "text", "text": "x"}], "usage": u}}) + "\n")
PY
j="$("${U[@]}" --session sx --days 0 --project "$T/repo-b" --json)"
if python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["main_calls"]==1' "$j"; then ok "--session: shared message id counted once, other sessions left out"; else no "--session main_calls: $j"; fi
"${U[@]}" --session nosuch >/dev/null 2>"$T/err"; rc=$?
[ "$rc" = 1 ] && has "$(cat "$T/err")" "nosuch" "--session unknown id: exit 1 and message" || no "--session unknown id (rc $rc)"

echo "weekly"
"${U[@]}" --weekly >/dev/null
inbox="$(cat "$HOME/.claude/agent-stack/lessons-inbox.md")"
has "$inbox" "| cost | token-usage agents-over-40" "stack entry added"
hasnt "$inbox" "$T" "stack entry names no path"
hasnt "$inbox" "hand-run" "project finding kept out of the stack inbox"
hasnt "$inbox" "gh run list" "no command in the stack inbox"
"${U[@]}" --weekly >/dev/null
inbox="$(cat "$HOME/.claude/agent-stack/lessons-inbox.md")"
n="$(grep -c 'token-usage agents-over-40' <<<"$inbox")"
[ "$n" = 1 ] && ok "no duplicate entry" || no "entry added $n times"
has "$inbox" "(seen again" "repeat marked seen again"
out="$("${U[@]}" --last --project "$T/repo-a")"
has "$out" "sessions in $T/repo-a" "last report: this repo's hand run"
out="$("${U[@]}" --last --project "$T/repo-b")"
hasnt "$out" "gh run list" "last report: other repo's hand run left out"
out="$("${U[@]}" --project "$T/repo")"
has "$out" "0 sessions" "project filter matches whole folders only"
ls "$XDG_STATE_HOME/agent-stack/token-usage/"*.md >/dev/null 2>&1 && ok "report saved" || no "report saved"

echo "timer"
export AGENT_TOKEN_USAGE_SCHEDULER=systemd
"${U[@]}" --enable >/dev/null
[ -f "$XDG_CONFIG_HOME/systemd/user/agent-token-usage.timer" ] && ok "systemd timer written" || no "systemd timer written"
has "$("${U[@]}" --status)" "token report: systemd" "status systemd"
"${U[@]}" --disable >/dev/null
[ ! -f "$XDG_CONFIG_HOME/systemd/user/agent-token-usage.timer" ] && ok "systemd timer removed" || no "systemd timer removed"
cat > "$T/stub/crontab" <<EOF
#!/bin/sh
if [ "\$1" = -l ]; then cat "$T/cron" 2>/dev/null; else cat > "$T/cron"; fi
EOF
chmod 755 "$T/stub/crontab"; export PATH="$T/stub:$PATH" AGENT_TOKEN_USAGE_SCHEDULER=cron
echo "0 1 * * * other job" > "$T/cron"
"${U[@]}" --enable >/dev/null; "${U[@]}" --refresh >/dev/null
[ "$(grep -c 'agent-token-usage' "$T/cron")" = 1 ] && ok "cron line once after refresh" || no "cron line count"
has "$("${U[@]}" --status)" "token report: cron" "status cron"
"${U[@]}" --disable >/dev/null
hasnt "$(cat "$T/cron")" "agent-token-usage" "cron line removed"
has "$(cat "$T/cron")" "other job" "other cron lines kept"

echo "token-usage: $pass passed, $fail failed"
[ "$fail" = 0 ]
