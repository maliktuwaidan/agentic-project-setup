#!/bin/sh
# agent-cpu-gate: no new subagent while the server uses more than half of its total CPU (decision 44).
#   agent-cpu-gate hook      PreToolUse hook for the Agent tool: waits for a free CPU, then allows (no output)
#                            or denies with a reason. Agents that already run are never touched.
#   agent-cpu-gate status    one line; exit 0 at or under the limit, 1 over it (use it before a heavy run)
#   agent-cpu-gate run -- <cmd> [args...]
#                            one machine-wide queue for heavy runs (full tests, preflight, release): flock on
#                            AGENT_HEAVY_LOCK (/tmp/agent-heavy-run.lock), waits up to AGENT_HEAVY_WAIT s (3600),
#                            then exit 75; otherwise the command's own exit code
#
# CPU use = busy share of all cores over 2 s, from /proc/stat (the whole server, every user; not the load average).
# Env (settings.json "env", kept on updates): AGENT_CPU_MAX=50 (percent; 100 turns the gate off),
# AGENT_CPU_WAIT=20 (seconds the hook waits for a free CPU before it denies; at most 50, the hook timeout is 60).
# Fails open: when CPU use cannot be read, the agent starts.
set -u
WINDOW=2
STAT="${AGENT_CPU_STAT:-/proc/stat}"   # another file only in tests

num() { case "$1" in ''|*[!0-9]*) echo "$2" ;; *) echo "$1" ;; esac; }
MAX="$(num "${AGENT_CPU_MAX:-}" 50)"
WAIT="$(num "${AGENT_CPU_WAIT:-}" 20)"; [ "$WAIT" -le 50 ] || WAIT=50

# "<busy> <total>" ticks: user nice system idle iowait irq softirq steal (guest time is already inside user).
# printf %.0f: print would round counters over 2^31 on some awks.
ticks() { awk '$1 == "cpu" { for (i = 2; i <= 9; i++) t += $i; printf "%.0f %.0f\n", t - $5 - $6, t; f = 1; exit } END { exit !f }' "$STAT" 2>/dev/null; }

cpu_pct() { # busy percent over one window, rounded up; fails when it cannot be read
  a="$(ticks)" || return 1
  sleep "$WINDOW"
  b="$(ticks)" || return 1
  # shellcheck disable=SC2086
  set -- $a $b
  awk -v b0="$1" -v t0="$2" -v b1="$3" -v t1="$4" 'BEGIN {
    d = t1 - t0; if (d <= 0) exit 1
    p = 100 * (b1 - b0) / d; if (p < 0) p = 0
    r = int(p); if (p > r) r++
    print r }'
}

case "${1:-}" in
  hook)
    cat >/dev/null 2>&1   # the event JSON is not needed: settings.json matches the Agent tool only
    [ "$MAX" -lt 100 ] || exit 0
    waited=0
    while :; do
      p="$(cpu_pct)" || exit 0
      [ "$p" -gt "$MAX" ] || exit 0
      waited=$((waited + WINDOW))
      [ "$waited" -lt "$WAIT" ] || break
    done
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"CPU gate: %s%% of total CPU in use after %s s (limit %s%%). No new agent now; running agents go on. Dispatch this one again after the next agent reports. No agent running: do the step yourself in this session. Never retry in a loop."}}\n' \
      "$p" "$waited" "$MAX" ;;
  status)
    p="$(cpu_pct)" || { echo "cpu: cannot read $STAT (the gate lets agents start)"; exit 0; }
    if [ "$MAX" -ge 100 ]; then echo "cpu: $p% of total in use, gate off (AGENT_CPU_MAX=$MAX)"
    elif [ "$p" -gt "$MAX" ]; then echo "cpu: $p% of total in use, limit $MAX%: start no new agent"; exit 1
    else echo "cpu: $p% of total in use, limit $MAX%: free"; fi ;;
  run)
    shift; [ "${1:-}" != -- ] || shift
    [ $# -gt 0 ] || { echo "usage: agent-cpu-gate run -- <cmd> [args...]" >&2; exit 2; }
    L="${AGENT_HEAVY_LOCK:-/tmp/agent-heavy-run.lock}"
    { [ -e "$L" ] || { : >>"$L"; chmod 0666 "$L"; }; } 2>/dev/null   # world-writable: every user's session shares it
    exec 9<"$L" || exit 1   # read-only: an O_CREAT open of another user's file in /tmp fails (fs.protected_regular)
    if ! flock -n 9; then
      echo "heavy-run queue: waiting for $(cat "$L.holder" 2>/dev/null || echo "another heavy run")" >&2
      flock -w "$(num "${AGENT_HEAVY_WAIT:-}" 3600)" 9 || { echo "heavy-run queue: gave up waiting" >&2; exit 75; }
    fi
    { echo "$*" >"$L.holder"; chmod 0666 "$L.holder"; } 2>/dev/null
    "$@" 9<&-; exit $? ;;   # 9<&-: a process the command leaves running must not keep the lock
  *) sed -n '2,15s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
