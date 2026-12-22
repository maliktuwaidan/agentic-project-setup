#!/usr/bin/env bash
# agent-mcp-share: one copy of each MCP server per server, used by every Claude session (decision 55).
# Claude Code starts its own copy of every stdio MCP server in every session. This runs each one once behind a local
# bridge (mcp-proxy, pinned) and gives the sessions a URL instead. Opt-in: nothing runs until you add a server.
#   agent-mcp-share add NAME [--into FILE] -- CMD [ARGS...]   share a stdio server; --into writes its entry to a .mcp.json
#   agent-mcp-share import FILE [NAME...]   move the stdio servers of a .mcp.json into the bridge (backup kept; a server
#                                           that does not answer stays as it was)
#   agent-mcp-share rm NAME | list | entry NAME | status | start | stop | restart | upgrade
#   agent-mcp-share serve                   run the bridge in the foreground (the service runs this)
# The bridge listens on 127.0.0.1 only and wants a token: sessions send ${AGENT_MCP_SHARE_TOKEN} (settings.json env).
# Not for servers that keep state per client (a browser) or per repo (a code graph): those stay per session.
# Adding or removing a server restarts the bridge; Claude Code reconnects by itself.
set -euo pipefail
PROXY_V="0.15.2"            # sparfenyuk/mcp-proxy on PyPI, MIT, 2026-12-01; bump: UPGRADE.md part 2
PYREQ=">=3.11.5,<3.15"      # same range as graphify
DIR="${XDG_CONFIG_HOME:-$HOME/.config}/agent-stack/mcp-share"
REG="$DIR/servers.json"; TOK="$DIR/token"; PORTF="$DIR/port"; ENVF="$DIR/path"; PIDF="$DIR/pid"; LOG="$DIR/bridge.log"
SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"; UNIT="agent-mcp-share.service"; TAG="# agent-mcp-share"
SELF="$HOME/.local/bin/agent-mcp-share"
export PATH="$HOME/.local/bin:$PATH"   # cron and timers start with a short PATH; mcp-proxy and uv live here
# a timer or cron job has no XDG_RUNTIME_DIR: without it systemctl --user cannot reach a running user session
if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$(id -u)" ]; then XDG_RUNTIME_DIR="/run/user/$(id -u)"; export XDG_RUNTIME_DIR; fi

die() { echo "agent-mcp-share: $*" >&2; exit 1; }
say() { echo "agent-mcp-share: $*"; }
have() { command -v "$1" >/dev/null 2>&1; }
names() { jq -r '.mcpServers | keys[]' "$REG" 2>/dev/null; }
count() { jq -r '.mcpServers | length' "$REG" 2>/dev/null || echo 0; }
port() { cat "$PORTF" 2>/dev/null || echo 8930; }
url() { echo "http://127.0.0.1:$(port)/servers/$1/mcp"; }
entry() { jq -nc --arg u "$(url "$1")" '{type:"http", url:$u, headers:{Authorization:"Bearer ${AGENT_MCP_SHARE_TOKEN}"}}'; }
valid() { case "$1" in ''|*[!A-Za-z0-9_-]*) die "name '$1': letters, digits, - and _ only" ;; esac; }
mode() { # how the bridge is kept running: systemd (user), cron, or plain; AGENT_MCP_SHARE_MODE overrides (tests).
  # What is set up already wins, so a later call from another place (a timer, cron) does not start a second way.
  if [ -n "${AGENT_MCP_SHARE_MODE:-}" ]; then echo "$AGENT_MCP_SHARE_MODE"
  elif [ -f "$UNIT_DIR/$UNIT" ] && have systemctl; then echo systemd
  elif have crontab && grep -qF "$TAG" <<<"$(crontab -l 2>/dev/null)"; then echo cron
  elif have systemctl && systemctl --user show-environment >/dev/null 2>&1; then echo systemd
  elif have crontab; then echo cron
  else echo plain; fi
}

init() { # state folder, token, port, the token in settings.json env (mode 600: the token is all that guards the bridge)
  have jq || die "jq missing"; have curl || die "curl missing"
  mkdir -p "$DIR"; chmod 700 "$DIR"
  [ -s "$REG" ] || { echo '{"mcpServers":{}}' > "$REG"; chmod 600 "$REG"; }
  [ -s "$TOK" ] || { (umask 077; od -An -N24 -tx1 /dev/urandom | tr -d ' \n' > "$TOK"); }
  if [ ! -s "$PORTF" ]; then   # first free port from 8930: one bridge per user
    p=8930; while (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; do p=$((p + 1)); [ "$p" -lt 8960 ] || die "no free port from 8930 to 8959"; done
    echo "$p" > "$PORTF"
  fi
  [ -s "$ENVF" ] || keep_path
  [ -f "$SETTINGS" ] || { mkdir -p "${SETTINGS%/*}"; echo '{}' > "$SETTINGS"; }
  if [ "$(jq -r '.env.AGENT_MCP_SHARE_TOKEN // ""' "$SETTINGS")" != "$(cat "$TOK")" ]; then
    (umask 077; jq --arg t "$(cat "$TOK")" '.env = ((.env // {}) + {AGENT_MCP_SHARE_TOKEN: $t})' "$SETTINGS" > "$SETTINGS.tmp") && mv "$SETTINGS.tmp" "$SETTINGS"
  fi
  chmod 600 "$SETTINGS"
}
keep_path() { printf '%s\n' "$PATH" > "$ENVF"; }   # the owner's PATH at add or import: the service has a short one

bridge_ok() { have mcp-proxy && [ "$(mcp-proxy --version 2>/dev/null | awk '{print $NF}')" = "$PROXY_V" ]; }
ensure_bridge() {
  bridge_ok && return 0
  have uv || die "uv missing: run ~/agent-stack/install.sh first"
  say "installing mcp-proxy $PROXY_V"
  uv tool install --force --python "$PYREQ" "mcp-proxy==$PROXY_V" >/dev/null || die "mcp-proxy install failed"
  bridge_ok || die "mcp-proxy $PROXY_V not on PATH after install (is ~/.local/bin on PATH?)"
}

serve() {
  [ -s "$REG" ] && [ "$(count)" -gt 0 ] || die "no server yet: agent-mcp-share add NAME -- CMD"
  [ ! -s "$ENVF" ] || PATH="$(cat "$ENVF")"; export PATH
  MCP_PROXY_AUTH_TOKEN="$(cat "$TOK")"; export MCP_PROXY_AUTH_TOKEN
  cd "$HOME"
  exec mcp-proxy --host 127.0.0.1 --port "$(port)" --pass-environment --named-server-config "$REG"
}

running() { # the bridge answers on its port (any HTTP answer, a 401 too)
  [ "$(curl -s -m 3 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$(port)/status" 2>/dev/null)" != 000 ]
}
stop() {
  case "$(mode)" in
    systemd) systemctl --user stop "$UNIT" 2>/dev/null || true ;;
    *) if [ -s "$PIDF" ]; then # the bridge exits before its backends finish their cleanup (they are orphaned): wait for all
         # shortcut: direct children only (a backend behind npx or a shell wrapper is a grandchild), walk the tree if one lingers
         p="$(cat "$PIDF")"; all="$p $(pgrep -P "$p" 2>/dev/null | tr '\n' ' ' || true)"; kill "$p" 2>/dev/null || true
         for _ in $(seq 1 20); do alive=0; for q in $all; do kill -0 "$q" 2>/dev/null && alive=1; done
           [ "$alive" = 0 ] && break; sleep 0.5; done; rm -f "$PIDF"; fi ;;
  esac
  for _ in 1 2 3 4 5 6 7 8 9 10; do running || return 0; sleep 0.5; done
}
start() { # also sets up the start at boot
  [ "$(count)" -gt 0 ] || return 0
  ensure_bridge
  case "$(mode)" in
    systemd)
      mkdir -p "$UNIT_DIR"
      printf '[Unit]\nDescription=agent-stack shared MCP servers (agent-mcp-share)\n\n[Service]\nExecStart=%s serve\nRestart=on-failure\nRestartSec=5\n\n[Install]\nWantedBy=default.target\n' "$SELF" > "$UNIT_DIR/$UNIT"
      systemctl --user daemon-reload && systemctl --user enable "$UNIT" >/dev/null 2>&1 && systemctl --user restart "$UNIT" || die "systemctl --user start failed"
      [ "$(loginctl show-user "${USER:-$(id -un)}" -p Linger --value 2>/dev/null)" = yes ] || loginctl enable-linger "${USER:-$(id -un)}" 2>/dev/null \
        || say "note: the bridge stops when you log out. Ask root once: loginctl enable-linger ${USER:-$(id -un)}" ;;
    *)
      if [ "$(mode)" = cron ] && ! grep -qF "$TAG" <<<"$(crontab -l 2>/dev/null)"; then
        { crontab -l 2>/dev/null || true; echo "@reboot $SELF start >/dev/null 2>&1 $TAG"; } | crontab - || say "note: crontab write failed, start it after a reboot: agent-mcp-share start"
      fi
      running || { nohup "$0" serve >> "$LOG" 2>&1 < /dev/null & echo $! > "$PIDF"; } ;;
  esac
  for _ in $(seq 1 60); do running && return 0; sleep 0.5; done
  die "the bridge did not start: $([ "$(mode)" = systemd ] && echo "journalctl --user -u $UNIT" || echo "$LOG")"
}
restart() { stop; if [ "$(count)" -gt 0 ]; then start; else unschedule; fi; }
unschedule() { # nothing left to serve: no service at boot
  case "$(mode)" in
    systemd) systemctl --user disable "$UNIT" >/dev/null 2>&1 || true; rm -f "$UNIT_DIR/$UNIT" ;;
    cron) { crontab -l 2>/dev/null | grep -vF "$TAG" || true; } | crontab - 2>/dev/null || true ;;
  esac
}

answers() { # answers NAME [seconds]: the server behind the bridge takes an MCP initialize
  local n="$1" t="${2:-30}" code
  for _ in $(seq 1 "$t"); do
    code="$(curl -s -m 20 -o /dev/null -w '%{http_code}' -X POST "$(url "$n")" -H "Authorization: Bearer $(cat "$TOK")" \
      -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
      -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"agent-mcp-share","version":"1"}}}' 2>/dev/null)" || true
    [ "$code" = 200 ] && return 0
    sleep 1
  done
  return 1
}
reg_set() { jq --arg n "$1" --argjson v "$2" '.mcpServers[$n] = $v' "$REG" > "$REG.tmp" && mv "$REG.tmp" "$REG" && chmod 600 "$REG"; }
reg_del() { jq --arg n "$1" 'del(.mcpServers[$n])' "$REG" > "$REG.tmp" && mv "$REG.tmp" "$REG" && chmod 600 "$REG"; }
others() { # more than one human account: the token is the only thing between them and these servers
  [ "$(awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /(nologin|false)$/' /etc/passwd 2>/dev/null | wc -l)" -le 1 ] \
    || say "note: this server has other user accounts. They cannot use the bridge without the token in $TOK (mode 600)."
}

cmd="${1:-}"; [ $# -eq 0 ] || shift
case "$cmd" in
  add)
    name="${1:-}"; valid "$name"; shift; into=""
    [ "${1:-}" != --into ] || { into="${2:-}"; shift 2; }
    [ "${1:-}" = -- ] && shift && [ $# -gt 0 ] || die "usage: agent-mcp-share add NAME [--into FILE] -- CMD [ARGS...]"
    init; keep_path; ensure_bridge
    c="$1"; shift; a='[]'   # arguments as a JSON list (jq --args would read one that starts with - as its own option)
    [ $# -eq 0 ] || a="$(printf '%s\0' "$@" | jq -Rsc 'split("\u0000") | .[:-1]')"
    reg_set "$name" "$(jq -nc --arg c "$c" --argjson a "$a" '{command: $c, args: $a}')"
    ( restart ) && answers "$name" || { reg_del "$name"; restart; die "$name did not answer through the bridge: removed again (try the command by hand)"; }
    if [ -n "$into" ]; then
      [ -f "$into" ] || echo '{"mcpServers":{}}' > "$into"
      jq --arg n "$name" --argjson e "$(entry "$name")" '.mcpServers[$n] = $e' "$into" > "$into.tmp" && mv "$into.tmp" "$into"
    fi
    say "$name is shared. Entry for a .mcp.json:"; printf '  "%s": %s\n' "$name" "$(entry "$name")"; others ;;
  import)
    file="${1:-}"; [ -f "$file" ] || die "usage: agent-mcp-share import FILE [NAME...]"; shift
    init; keep_path; ensure_bridge
    sel='.mcpServers // {} | to_entries[] | select((.value.type // "stdio") == "stdio" and (.value.command | type) == "string")
      | select($only == "  " or (.key as $k | $only | contains(" " + $k + " ")))'
    # Claude Code fills ${VAR} in a .mcp.json itself; the bridge would pass the text as it is
    skip="$(jq -r "$sel"' | select(.value | tostring | test("\\$\\{")) | .key' --arg only " $* " "$file" | tr '\n' ' ')"
    [ -z "$skip" ] || say "uses \${VAR}, left as it was (write the value into a wrapper script first): $skip"
    want="$(jq -r "$sel"' | select(.value | tostring | test("\\$\\{") | not) | .key' --arg only " $* " "$file")"
    [ -n "$want" ] || { say "no stdio server to move in $file"; exit 0; }
    for n in $want; do valid "$n"; done
    for n in $want; do reg_set "$n" "$(jq -c --arg n "$n" '.mcpServers[$n] | {command, args: (.args // []), env: (.env // {})}' "$file")"; done
    ( restart ) || { for n in $want; do reg_del "$n"; done; restart; die "the bridge did not start with the new servers: nothing was moved"; }
    bad=""; good=""
    for n in $want; do if answers "$n"; then good="$good $n"; else bad="$bad $n"; reg_del "$n"; fi; done
    [ -z "$bad" ] || restart
    if [ -n "$good" ]; then
      bak="$file.bak-$(date +%Y%m%d-%H%M%S)"; cp -p "$file" "$bak"
      for n in $good; do jq --arg n "$n" --argjson e "$(entry "$n")" '.mcpServers[$n] = $e' "$file" > "$file.tmp" && cat "$file.tmp" > "$file" && rm -f "$file.tmp"; done
      say "moved:$good (backup: $bak). New Claude sessions use the shared copies."
    fi
    others
    [ -z "$bad" ] || die "did not answer through the bridge, left as they were:$bad" ;;
  rm)
    name="${1:-}"; valid "$name"; [ -s "$REG" ] && jq -e --arg n "$name" '.mcpServers | has($n)' "$REG" >/dev/null || die "$name is not shared"
    reg_del "$name"; restart
    say "$name removed. Put its old entry back in your .mcp.json (see the .bak file), or delete the entry." ;;
  list) names ;;
  entry) valid "${1:-}"; entry "$1" ;;
  status)
    [ -s "$REG" ] && [ "$(count)" -gt 0 ] || { echo "no shared MCP server (agent-mcp-share add NAME -- CMD)"; exit 0; }
    r=0; running && s=up || { s=DOWN; r=1; }
    echo "bridge: $s on 127.0.0.1:$(port) ($(mode)), mcp-proxy $(mcp-proxy --version 2>/dev/null | awk '{print $NF}') (pin $PROXY_V), $(count) server(s)"
    for n in $(names); do if [ "$s" = up ] && answers "$n" 3; then echo "  ok    $n  $(url "$n")"; else echo "  FAIL  $n"; r=1; fi; done
    exit "$r" ;;
  start) init; start ;;
  stop) stop ;;
  restart) init; restart ;;
  upgrade) [ -s "$REG" ] && [ "$(count)" -gt 0 ] || exit 0; init; bridge_ok || { ensure_bridge; restart; } ;;   # init: settings.json back to 600
  serve) serve ;;
  *) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; [ "$cmd" = --help ] || [ "$cmd" = -h ] || exit 2 ;;
esac
