#!/usr/bin/env bash
# agent-mcp-share: one copy of a stdio MCP server behind the bridge, token check, import of a .mcp.json, rollback, rm.
# Runs the real mcp-proxy at the pin of mcp-share.sh (CI installs it); without it the test is skipped, or fails with
# MCP_SHARE_TEST_NEEDS_BRIDGE=1. The port search runs without it. Temp HOME, plain mode: no systemd unit and no crontab line.
# usage: tests/mcp-share-test.sh <kit dir>
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="${1:?usage: mcp-share-test.sh <kit dir>}"; [ -f "$KIT/mcp-share.sh" ] || { echo "not a kit dir: $KIT" >&2; exit 2; }
V="$(sed -n 's/^PROXY_V="\([^"]*\)".*/\1/p' "$KIT/mcp-share.sh")"
T="$(mktemp -d)"; mkdir -p "$T/home"
pass=0; fail=0; ok() { echo "  PASS $1"; pass=$((pass + 1)); }; no() { echo "  FAIL $1"; fail=$((fail + 1)); }

echo "port: none recorded yet (needs no bridge: start with no server only sets up the state)"
first_start() { HOME="$T/$1" XDG_CONFIG_HOME="$T/$1/.config" AGENT_MCP_SHARE_MODE=plain CLAUDE_CONFIG_DIR="$T/$1/.claude" bash "$KIT/mcp-share.sh" start >/dev/null 2>&1; cat "$T/$1/.config/agent-stack/mcp-share/port" 2>/dev/null; }
busy() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
p1="$(first_start p1)"
[[ "$p1" =~ ^89[345][0-9]$ ]] && ! busy "$p1" && ok "a free port is chosen and recorded" || no "port: '$p1'"
exec 3< <(exec python3 -c 'import socket, sys, time; s = socket.socket(); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(8); print(flush=True); time.sleep(60)' "$p1"); holder=$!
read -r -t 20 <&3; p2="$(first_start p2)"
[[ "$p2" =~ ^89[345][0-9]$ ]] && [ "$p2" != "$p1" ] && ok "that port busy: another one is chosen" || no "busy $p1, chosen '$p2'"
kill "$holder" 2>/dev/null; exec 3<&-

if ! command -v mcp-proxy >/dev/null 2>&1 || [ "$(mcp-proxy --version 2>/dev/null | awk '{print $NF}')" != "$V" ]; then
  rm -rf "$T"
  [ "${MCP_SHARE_TEST_NEEDS_BRIDGE:-0}" = 1 ] && { echo "mcp-share-test: mcp-proxy $V is not on PATH" >&2; exit 1; }
  echo "mcp-share-test: SKIP of the bridge tests, mcp-proxy $V is not on PATH ($pass passed, $fail failed)"; [ "$fail" = 0 ]; exit
fi
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" AGENT_MCP_SHARE_MODE=plain; unset CLAUDE_CONFIG_DIR
S=(bash "$KIT/mcp-share.sh"); D="$XDG_CONFIG_HOME/agent-stack/mcp-share"
# an own free port: two runs at once would both take the first one from 8930
mkdir -p "$D"; python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])' > "$D/port"

cat > "$T/srv.py" <<'PY'   # a stdio MCP server with the standard library only: one tool that returns its pid
import json, os, sys, time
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    m = json.loads(line); mid = m.get("id"); meth = m.get("method")
    if mid is None:
        continue
    if meth == "initialize":
        r = {"protocolVersion": m["params"].get("protocolVersion", "2025-06-18"), "capabilities": {"tools": {}},
             "serverInfo": {"name": "stub", "version": "1"}}
    elif meth == "tools/list":
        r = {"tools": [{"name": "whoami", "description": "backend pid", "inputSchema": {"type": "object", "properties": {}}}]}
    elif meth == "tools/call":
        r = {"content": [{"type": "text", "text": "pid=%d env=%s" % (os.getpid(), os.environ.get("STUB_ENV", "-"))}]}
    else:
        r = {}
    print(json.dumps({"jsonrpc": "2.0", "id": mid, "result": r}), flush=True)
time.sleep(1)   # cleanup after stdin closes, as a real server does: stop must wait for it (the bridge closes its port first)
PY
cat > "$T/call.py" <<'PY'   # one MCP client session over streamable HTTP: initialize, then call the tool; prints its text
import json, re, sys, urllib.request
url, tok = sys.argv[1], sys.argv[2]
def post(body, sid=None):
    h = {"Authorization": "Bearer " + tok, "Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if sid:
        h["Mcp-Session-Id"] = sid
    with urllib.request.urlopen(urllib.request.Request(url, data=json.dumps(body).encode(), headers=h), timeout=30) as r:
        return r.headers.get("mcp-session-id"), r.read().decode()
sid, _ = post({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {},
                                                                           "clientInfo": {"name": "test", "version": "1"}}})
post({"jsonrpc": "2.0", "method": "notifications/initialized"}, sid)
_, body = post({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "whoami", "arguments": {}}}, sid)
print(re.search(r"pid=\d+ env=[\w-]+", body).group(0))
PY
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' -X POST "$1" -H 'Content-Type: application/json' "${@:2}" -d '{}'; }

echo "add: one shared copy, token wanted"
out="$("${S[@]}" add demo -- python3 "$T/srv.py" 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -qF '"Authorization":"Bearer ${AGENT_MCP_SHARE_TOKEN}"' <<<"$out" && ok "add prints the entry with the token variable" || no "add: $rc $out"
U="$("${S[@]}" entry demo | jq -r .url)"; TOK="$(cat "$D/token")"
[ "$(code "$U")" = 401 ] && ok "no token: 401" || no "no token: $(code "$U")"
[ "$(code "$U" -H 'Authorization: Bearer wrong')" = 401 ] && ok "wrong token: 401" || no "wrong token"
case "$U" in http://127.0.0.1:*/servers/demo/mcp) ok "URL is on 127.0.0.1" ;; *) no "url: $U" ;; esac
a="$(python3 "$T/call.py" "$U" "$TOK")"; b="$(python3 "$T/call.py" "$U" "$TOK" & python3 "$T/call.py" "$U" "$TOK"; wait)"
[ -n "$a" ] && [ "$(printf '%s\n%s\n' "$a" "$b" | sort -u | wc -l)" = 1 ] && ok "3 client sessions, 2 at once: the same backend pid" || no "pids: $a / $b"
[ "$(pgrep -fc "$T/srv.py")" = 1 ] && ok "one backend process" || no "backends: $(pgrep -fc "$T/srv.py")"
[ "$(stat -c %a "$D/token")" = 600 ] && [ "$(stat -c %a "$D/servers.json")" = 600 ] && [ "$(stat -c %a "$D")" = 700 ] && ok "token and registry are private" || no "modes"
[ "$(jq -r .env.AGENT_MCP_SHARE_TOKEN "$HOME/.claude/settings.json")" = "$TOK" ] && ok "token is in settings.json env" || no "settings env"
"${S[@]}" status >/dev/null && ok "status: ok" || no "status"

echo "import: stdio servers move, the rest stays, a broken one is left as it was"
jq -n --arg s "$T/srv.py" '{mcpServers: {one: {command: "python3", args: [$s], env: {STUB_ENV: "fromfile"}}, two: {type: "stdio", command: "python3", args: [$s]},
  remote: {type: "http", url: "https://example.test/mcp"}, broken: {command: "/nonexistent/cmd", args: ["--x"]}}, other: 1}' > "$T/proj.mcp.json"
out="$("${S[@]}" import "$T/proj.mcp.json" 2>&1)"; rc=$?
[ "$rc" != 0 ] && grep -q 'left as they were: broken' <<<"$out" && ok "import reports the broken server and exits 1" || no "import: $rc $out"
jq -e '.mcpServers.one.type == "http" and .mcpServers.two.type == "http" and (.mcpServers.one.url | test("/servers/one/mcp$"))
  and .mcpServers.remote.url == "https://example.test/mcp" and .mcpServers.broken.command == "/nonexistent/cmd" and .other == 1' "$T/proj.mcp.json" >/dev/null \
  && ok "file: one and two are URLs, remote and broken untouched, other keys kept" || no "file: $(cat "$T/proj.mcp.json")"
ls "$T"/proj.mcp.json.bak-* >/dev/null 2>&1 && jq -e '.mcpServers.one.command == "python3"' "$T"/proj.mcp.json.bak-* >/dev/null && ok "backup holds the old entries" || no "backup"
[ "$("${S[@]}" list | tr '\n' ' ')" = "demo one two " ] && ok "registry: demo one two" || no "list: $("${S[@]}" list | tr '\n' ' ')"
grep -q 'env=fromfile' <<<"$(python3 "$T/call.py" "$("${S[@]}" entry one | jq -r .url)" "$TOK")" && ok "env of the entry reaches the shared copy" || no "env"
"${S[@]}" status >/dev/null && ok "status after import: all answer" || no "status after import"
cp "$T/proj.mcp.json" "$T/before"; "${S[@]}" import "$T/proj.mcp.json" one two >/dev/null 2>&1; cmp -s "$T/proj.mcp.json" "$T/before" && ok "import again: nothing to move, file unchanged" || no "second import changed the file"
jq -n --arg s "$T/srv.py" '{mcpServers: {vars: {command: "python3", args: [$s], env: {STUB_ENV: "${SOME_VAR}"}}}}' > "$T/vars.mcp.json"
out="$("${S[@]}" import "$T/vars.mcp.json" 2>&1)"
grep -q 'left as it was.*vars' <<<"$out" && jq -e '.mcpServers.vars.command == "python3"' "$T/vars.mcp.json" >/dev/null && ! grep -qx vars <<<"$("${S[@]}" list)" \
  && ok "an entry that uses \${VAR} is left as it was, with a note" || no "vars: $out"
[ "$(stat -c %a "$HOME/.claude/settings.json")" = 600 ] && chmod 644 "$HOME/.claude/settings.json" && "${S[@]}" upgrade && [ "$(stat -c %a "$HOME/.claude/settings.json")" = 600 ] \
  && ok "settings.json with the token is mode 600, and upgrade puts that back" || no "settings.json mode: $(stat -c %a "$HOME/.claude/settings.json")"
echo "/somewhere/else" > "$D/path"; "${S[@]}" upgrade; [ "$(cat "$D/path")" = /somewhere/else ] && ok "upgrade keeps the PATH saved at add or import" || no "upgrade changed the saved PATH"
out="$("${S[@]}" add broken2 -- /nonexistent/cmd 2>&1)"; rc=$?
[ "$rc" != 0 ] && ! grep -qx broken2 <<<"$("${S[@]}" list)" && "${S[@]}" status >/dev/null && ok "add of a broken command: removed again, the others still answer" || no "add broken: $rc $out"
"${S[@]}" add 'bad name' -- true >/dev/null 2>&1 && no "a name with a space was taken" || ok "name with a space refused"

echo "rm and stop"
"${S[@]}" rm two >/dev/null && [ "$(code "$("${S[@]}" entry two | jq -r .url)" -H "Authorization: Bearer $TOK")" != 200 ] && "${S[@]}" status >/dev/null && ok "rm: two is gone, the rest answers" || no "rm"
"${S[@]}" rm one >/dev/null; "${S[@]}" rm demo >/dev/null
[ "$(pgrep -fc "$T/srv.py")" = 0 ] && ! curl -s -m 2 -o /dev/null "http://127.0.0.1:$(cat "$D/port")/status" && ok "last server removed: bridge and backends stopped" || no "still running: $(pgrep -fc "$T/srv.py")"
grep -q 'no shared MCP server' <<<"$("${S[@]}" status)" && ok "status with no server: says so, exit 0" || no "empty status"
[ -z "$(crontab -l 2>/dev/null | grep -F agent-mcp-share)" ] && [ ! -e "$XDG_CONFIG_HOME/systemd/user/agent-mcp-share.service" ] && ok "plain mode wrote no unit and no crontab line" || no "service files written"
echo 999999 > "$D/pid"; out="$(timeout 30 "${S[@]}" stop 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ ! -e "$D/pid" ] && ok "stop with a stale pid file: exit 0, file removed" || no "stale pid stop: $rc $out"
sleep 300 & z=$!; echo "$z" > "$D/pid"; out="$(timeout 30 "${S[@]}" stop 2>&1)"; rc=$?
! kill -0 "$z" 2>/dev/null && [ "$rc" = 0 ] && [ ! -e "$D/pid" ] && ok "stop of a bridge with no child: killed, exit 0" || { no "childless stop: $rc $out"; kill "$z" 2>/dev/null; }
wait "$z" 2>/dev/null

echo "cron mode (a stub crontab): one @reboot line, gone with the last server"
mkdir -p "$T/bin"; printf '#!/bin/sh\n[ "$1" = -l ] && { cat "%s/cron" 2>/dev/null; exit 0; }\ncat > "%s/cron"\n' "$T" "$T" > "$T/bin/crontab"; chmod +x "$T/bin/crontab"
(
  export PATH="$T/bin:$PATH"; unset AGENT_MCP_SHARE_MODE; systemctl() { return 1; }; export -f systemctl
  "${S[@]}" add c1 -- python3 "$T/srv.py" >/dev/null 2>&1; "${S[@]}" restart >/dev/null 2>&1
  [ "$(grep -c '^@reboot .*agent-mcp-share start .*# agent-mcp-share$' "$T/cron")" = 1 ] && grep -q '(cron)' <<<"$("${S[@]}" status)" || exit 1
  "${S[@]}" rm c1 >/dev/null 2>&1; ! grep -q agent-mcp-share "$T/cron"
) && ok "cron: one line after add and restart, status says cron, no line after rm" || no "cron: $(cat "$T/cron" 2>/dev/null)"
"${S[@]}" stop >/dev/null 2>&1; pkill -f "$T/srv.py" 2>/dev/null
echo "mcp-share-test: $pass passed, $fail failed"; [ "$fail" = 0 ] && rm -rf "$T"; [ "$fail" = 0 ]
