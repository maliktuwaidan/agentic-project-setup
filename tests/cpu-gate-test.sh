#!/usr/bin/env bash
# Usage: tests/cpu-gate-test.sh <kit dir>
# agent-cpu-gate: allow, deny, wait, opt-out and fail-open, on a fake /proc/stat. A stub `sleep` moves its
# counters forward: each call takes the next busy percent from $T/plan (the last one repeats).
set -uo pipefail
KIT="$1"; T="$(mktemp -d)"; fails=0
[ -f "$KIT/cpu-gate.sh" ] || { echo "usage: $0 <kit dir>"; exit 2; }
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
mkdir -p "$T/bin"; export AGENT_CPU_STAT="$T/stat" T
unset AGENT_CPU_MAX AGENT_CPU_WAIT
cat > "$T/bin/sleep" <<'S'
#!/usr/bin/env bash
read -r p < "$T/plan"; [ "$(wc -l < "$T/plan")" -le 1 ] || sed -i 1d "$T/plan"
read -r b i < "$T/ticks"; b=$((b + p * 10)); i=$((i + 1000 - p * 10))
echo "$b $i" > "$T/ticks"; echo x >> "$T/sleeps"
# idle time split over idle and iowait; guest (column 10) repeats user time and must not count twice
echo "cpu  $b 0 0 $((i - 100)) 100 0 0 0 $b 0" > "$T/stat"
S
chmod +x "$T/bin/sleep"
setup() { printf '%s\n' "$@" > "$T/plan"; echo "5000 9000" > "$T/ticks"; : > "$T/sleeps"; echo "cpu  5000 0 0 8900 100 0 0 0 5000 0" > "$T/stat"; }
hook() { out="$(printf '{"tool_name":"Agent"}' | PATH="$T/bin:$PATH" sh "$KIT/cpu-gate.sh" hook)"; rc=$?; }
stat_() { out="$(PATH="$T/bin:$PATH" sh "$KIT/cpu-gate.sh" status)"; rc=$?; }
allowed() { [ "$rc" = 0 ] && [ -z "$out" ]; }
denied() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny"' <<<"$out" >/dev/null; }
sleeps() { wc -l < "$T/sleeps" | tr -d ' '; }

setup 20; hook; allowed && [ "$(sleeps)" = 1 ] && ok "20%: allowed after one window" || no "20%: $rc $out"
setup 50; hook; allowed && ok "50%: allowed (limit is above 50)" || no "50%: $rc $out"
setup 51; hook; denied && ok "51%: denied" || no "51%: $rc $out"
setup 90; hook; denied && [ "$(sleeps)" = 10 ] && ok "90%: denied after 20 s" || no "90%: $(sleeps) windows, $out"
grep -q '90% of total CPU.*limit 50%.*do the step yourself' <<<"$out" && ok "reason: numbers and the way out" || no "reason: $out"
setup 90 80 30; hook; allowed && [ "$(sleeps)" = 3 ] && ok "CPU gets free while waiting: allowed" || no "wait: $(sleeps) windows, $out"
setup 90; AGENT_CPU_WAIT=0 hook; denied && [ "$(sleeps)" = 1 ] && ok "AGENT_CPU_WAIT=0: denied at once" || no "no wait: $(sleeps) $out"
setup 90; AGENT_CPU_WAIT=600 hook; denied && [ "$(sleeps)" = 25 ] && ok "wait capped at 50 s, under the hook timeout" || no "cap: $(sleeps)"
setup 70; AGENT_CPU_MAX=80 hook; allowed && ok "AGENT_CPU_MAX=80: 70% allowed" || no "max 80: $out"
setup 100; AGENT_CPU_MAX=100 hook; allowed && [ "$(sleeps)" = 0 ] && ok "AGENT_CPU_MAX=100: gate off, no wait" || no "off: $out"
setup 90; AGENT_CPU_MAX=abc hook; denied && ok "bad AGENT_CPU_MAX: default 50" || no "bad max: $out"
setup 90; rm "$T/stat"; AGENT_CPU_STAT="$T/none" hook; allowed && ok "unreadable CPU: fails open" || no "fail open: $rc $out"
setup 30; stat_; [ "$rc" = 0 ] && grep -q '30%.*free' <<<"$out" && ok "status: free, exit 0" || no "status free: $rc $out"
setup 75; stat_; [ "$rc" = 1 ] && grep -q '75%.*no new agent' <<<"$out" && ok "status: busy, exit 1" || no "status busy: $rc $out"
setup 70; echo "900000005000 900000009000" > "$T/ticks"; echo "cpu  900000005000 0 0 900000008900 100 0 0 0 0 0" > "$T/stat"; hook
denied && grep -q "70% of" <<<"$out" && ok "long uptime: large counters stay exact" || no "large counters: $out"
unset AGENT_CPU_STAT; out="$(AGENT_CPU_MAX=100 sh "$KIT/cpu-gate.sh" status)"
grep -Eq '^cpu: [0-9]+% ' <<<"$out" && ok "real /proc/stat: $out" || no "real: $out"
export AGENT_HEAVY_LOCK="$T/heavy.lock"; unset AGENT_HEAVY_WAIT
run_() { sh "$KIT/cpu-gate.sh" run "$@" >"$T/run.out" 2>"$T/run.err"; rc=$?; }
run_ -- sh -c 'exit 0'; [ "$rc" = 0 ] && ok "run: exit 0 passes through" || no "run 0: $rc"
run_ -- sh -c 'exit 3'; [ "$rc" = 3 ] && ok "run: exit 3 passes through" || no "run 3: $rc"
run_; [ "$rc" = 2 ] && grep -qi usage "$T/run.err" "$T/run.out" && ok "run: no command, usage, exit 2" || no "run bare: $rc"
: > "$T/marks"
for id in a b; do sh "$KIT/cpu-gate.sh" run -- sh -c 'echo s$0 >> "$1"; sleep 1; echo e$0 >> "$1"' "$id" "$T/marks" 2>/dev/null & done
wait
[ "$(wc -l < "$T/marks" | tr -d ' ')" = 4 ] && [ "$(sed -n 1p "$T/marks" | tr s e)" = "$(sed -n 2p "$T/marks")" ] \
  && [ "$(sed -n 3p "$T/marks" | tr s e)" = "$(sed -n 4p "$T/marks")" ] && ok "run: two concurrent runs do not overlap" || no "overlap: $(tr '\n' ' ' < "$T/marks")"
flock "$AGENT_HEAVY_LOCK" sleep 4 & holder=$!
sleep 0.5; AGENT_HEAVY_WAIT=1 run_ -- sh -c 'exit 0'
[ "$rc" = 75 ] && ok "run: wait timeout exits 75" || no "timeout: $rc"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rm -rf "$T"
[ "$fails" -eq 0 ]
