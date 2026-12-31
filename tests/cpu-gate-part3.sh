# shellcheck shell=bash disable=SC2015,SC2016,SC2154
# Part 3 of cpu-gate-test.sh (sourced, after part 2): notes, fetches and copies that pass, the digit before a redirect, who holds a long wait, the caller's environment.
nl=$'\n'
for c in 'git fetch -q origin' 'git fetch -q origin; git status -sb | head; git log --oneline -8 origin/main; gh pr list --state all --limit 10 --json number,state' 'git -C /x fetch --prune gitlab a/b' 'git fetch' \
  'git ls-remote gitlab main plan/a' 'git ls-remote --heads gitlab' 'git rev-list --left-right --count gitlab/main...HEAD' 'git ls-tree -r --name-only gitlab/main | grep -E "a|b"' \
  'git merge-base a b; git diff --stat a b' 'cp a b; ls -la b; cat b' 'cp -p "$F" /x/b.json && ls /x' 'echo "- 10:00 done" >> progress.md' 'cd /x && printf "%s\n" a >>$S/notes.txt; tail -n 2 $S/notes.txt' 'echo a > /x/run.log 2>&1' \
  "cat >> progress.md <<'EOF'${nl}- it's \$(make) \`make\` \\${nl}EOFx${nl}make; done${nl}EOF" "cd /x && cat > \$S/a.md <<'EOF'${nl}make${nl}EOF${nl}tail -n 3 \$S/a.md" "cat >>a.txt <<EOF${nl}plain; make & \"text${nl}EOF${nl}ls" "cat > a.md <<'EOF'${nl}EOF" \
  'cat a 2>/dev/null' 'cat a;ls 2>/dev/null' 'cat a2>/dev/null'; do
  setup 90; cmd "$c"; allowed && [ "$(sleeps)" = 0 ] && ok "busy, passes at once: ${c//$nl/ / }" || no "cheap held: $c: $(sleeps) $out"
done
for c in 'git fetch -q origin; make' 'git fetch -q origin && make' 'git fetch -q origin | sh' 'git fetch $(make)' 'git fetch --upload-pack=/x/a origin' 'git fetch --all' 'git fetch ext::make' 'git fetch /x/repo' 'git fetch ../repo' 'git fetch "ext::sh -c make"' 'git fetch --recurse-submodules origin' 'git fetch --multiple a b' 'git fetch --unshallow' 'git fetch -q $R' \
  'git ls-remote --upload-pack=make a' 'git ls-remote ext::make' 'git ls-remote --heads a; make' 'git rev-list --all' 'git rev-list --objects --count --all' 'git rev-list --count --all --objects' 'git rev-list --count a; make' 'git ls-tree -r a | sh' 'git ls-tree $(make)' 'git pull -q' \
  'cp -r a b' 'cp -a a b' 'cp -pR a b' 'cp --recursive a b' 'cp a b -r' 'cp /dev/zero b' 'cp a b; make' 'cp a b && make' 'cp a $(make)' 'cp a b | sh' 'cp a b & make' 'A=r; cp -$A a b' 'A=-r; cp $A a b' 'cpx a b' \
  'echo x >> a.md; make' 'echo x >> a.md && make' 'echo x | make >> a.md' 'echo $(make) >> a.md' 'echo "`make`" >> a.md' 'make >> a.md' 'make > a.log 2>&1' 'cat a.log >> a.log' 'cat a | cat >> a.log' 'cut -c1- a.log >> a.log' 'tail -n 5 a > b.md' 'echo x > a.sh' 'echo x >> ~/.bashrc' 'echo x > a.md.sh' 'echo x >> $(make).md' 'echo x > a.md < <(make)' 'echo x >a.md& make' '>a.md make' '> a.md' 'echo x >| a.md' \
  "cat >> a.md <<'EOF'${nl}a${nl}EOF${nl}make" "cat >> a.md <<'EOF' && make${nl}a${nl}EOF" "cat >> a.md <<'EOF' | sh${nl}make${nl}EOF" "cat >> a.md <<EOF${nl}\$(make)${nl}EOF" "cat >> a.md <<EOF${nl}\`make\`${nl}EOF" "cat >> a.md <<EOF${nl}a\\${nl}EOF${nl}make" "cat >> a.md <<'EOF'${nl}a${nl}EOF${nl}make${nl}EOF" \
  "cat >> a.md <<'EOF'${nl}a" "cat >> a.md <<-'EOF'${nl}a${nl}	EOF${nl}make${nl}EOF" "cat > a.sh <<'EOF'${nl}a${nl}EOF" "make; cat >> a.md <<'EOF'${nl}a${nl}EOF" "make | cat >> a.md <<'EOF'${nl}a${nl}EOF" "echo 'x${nl}cat >> a.md <<'EOF'${nl}a'; make; echo '${nl}EOF" "echo a # 'b${nl}cat >> a.md <<'EOF'${nl}a${nl}EOF" \
  "sh <<'EOF'${nl}make${nl}EOF" "cat <<'EOF' | sh${nl}make${nl}EOF" "xcat >> a.md <<'EOF'${nl}a${nl}EOF" "echo \$((1 << 2)); cat >> a.md <<'EOF'${nl}a${nl}EOF" "cat <<'A' >> b.md; cat >> a.md <<'EOF'${nl}A${nl}a${nl}EOF${nl}make" "cat >> a.md <<'EOF'${nl}a${nl}EOF${nl}cat >> a.md <<'B'${nl}a${nl}EOF${nl}make${nl}B" \
  'ps2>/dev/null' 'cat a; cat5>/dev/null' 'cd /x && ls3 >/dev/null' 'ps2>&1' 'cp a b 2>/dev/null; ps2>/dev/null' "$(printf 'echo a \001 b; make')" "$(printf 'cat a \001 b')"; do
  setup 90; AGENT_CPU_WAIT=0 cmd "$c"; denied && ok "busy, still held: ${c//$nl/ / }" || no "not held: $c: $out"
done
for c in "cat >> a.md <<'EOF'$(printf '\nE%.0s' $(seq 1900))" "cat >> a.md <<EOF$(printf '\nEOFa%.0s' $(seq 780))" "$(printf 'cat %.0s' $(seq 980))" "$(printf '2%.0s' $(seq 3990))>" "echo $(printf '> a.md%.0s' $(seq 560))b" "echo >$(printf 'a.md%.0s' $(seq 990))" \
  "git fetch$(printf ' -q%.0s' $(seq 1300)) /" "cp$(printf ' a%.0s' $(seq 1980)) -"; do
  setup 10; s=$(command date +%s%N); AGENT_CPU_MAX=100 AGENT_MEM_MAX=100 cmd "$c"; ms=$((($(command date +%s%N) - s) / 1000000))
  allowed && [ "$ms" -lt 1000 ] && ok "filter worst case ${c:0:12}: $ms ms" || no "filter slow ${c:0:12}: $ms ms $out"
done

# a wait of more than 60 s says what held the call, also when it starts in the end
printf '#!/bin/sh\ncase "$*" in *pcpu*) printf "150.5 node\\n90 node\\n30 beam\\n99 ps\\n0.1 idle\\n" ;; *) echo "300000 big-a" ;; esac\n' > "$T/bin/ps"; chmod +x "$T/bin/ps"
export AGENT_HEAVY_LOCK="$T/heavy6.lock"
context() { jq -e --arg w "$1" '.hookSpecificOutput | .hookEventName == "PreToolUse" and (has("permissionDecision") | not) and (.additionalContext | contains($w))' <<<"$out" >/dev/null; }
TOP='Top CPU by name (100% = one core): node 240% in 2, beam 30% in 1.'
setup 90 90 90 90 20; cmd 'make x'; [ "$rc" = 0 ] && context "waited 80 s in the start queue. When it began: $TOP" && ok "started after 80 s: the model hears what held it" || no "started, holder: $rc $out"
setup 90 90 90 20; cmd 'make x'; allowed && ok "started after 60 s: no text" || no "60 s: $out"
setup 90; cmd 'make x'; denied && grep -qF "$TOP" <<<"$out" && ! grep -q 'Heavy run\|Top memory' <<<"$out" && ok "held to the end: the refusal names what uses the CPU" || no "held, holder: $out"
setup 90; stat_; grep -qF "$TOP" <<<"$out" && ok "status names it too" || no "status, holder: $out"
setup 20; stat_; ! grep -q 'Top CPU' <<<"$out" && ok "status, server free: no names" || no "status free, holder: $out"
printf 'bash x "a\\b" $Y\n' > "$T/heavy6.lock.holder"; : > "$T/heavy6.lock"; setup 90; cmd 'make x'; denied && ! grep -q 'Heavy run' <<<"$out" && ok "an old holder file, no heavy run: not named" || no "stale holder: $out"
flock "$T/heavy6.lock" /bin/sleep 20 & holder=$!
command sleep 0.3; setup 90; cmd 'make x'; denied && grep -qF "$TOP Heavy run now: bash x ab Y." <<<"$out" && ok "a heavy run is named, without characters that break the answer" || no "heavy holder: $out"
pkill -P "$holder" 2>/dev/null; kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; rm -f "$T/bin/ps"

# what a heavy run leaves for others to see: a short name, never an argument or NAME=value; one that waits itself is not "now"
printf '#!/bin/sh\nexec /bin/sleep 20\n' > "$T/long.sh"; chmod +x "$T/long.sh"; echo 'MemTotal: 10000 kB
MemAvailable: 1000 kB' > "$T/mem90"
seen() { # seen <label> <text that names it> <first part of the text of a second run> <meminfo of the run> <cmd...>
  l="$1"; w="$2"; q="$3"; m="$4"; shift 4
  AGENT_MEMINFO="$m" AGENT_CPU_MAX=100 sh "$KIT/cpu-gate.sh" run -- "$@" 2>/dev/null & runner=$!
  command sleep 1; setup 90; cmd 'make x'; all="$out"; denied && grep -qF "$w" <<<"$out" && ok "refusal, $l: $w" || no "refusal, $l: $out"
  stat_; all+="$out"; grep -qF "$w" <<<"$out" && ok "status, $l: $w" || no "status, $l: $out"
  out="$(AGENT_HEAVY_WAIT=1 gate run -- true 2>&1)"; all+="$out"; grep -qF "waiting for $q" <<<"$out" && ok "second run, $l: $q" || no "second run, $l: $out"
  ! grep -q 'dummyvalue\|API_TOKEN\|--password' <<<"$all" && ! grep -rq 'dummyvalue\|API_TOKEN\|--password' "$T/state" "$T/heavy6.lock"* && ok "no argument is shown or stored, $l" || no "argument leaks, $l: $all $(cat "$T/heavy6.lock.holder")"
  [ "$m" != "$T/mem90" ] || { ! grep -q 'Heavy run now' <<<"$all" && ok "not named as running, $l" || no "waits, but is named as running, $l: $all"; }
  pkill -P "$runner" 2>/dev/null; kill "$runner" 2>/dev/null; wait "$runner" 2>/dev/null
}
setup 10
seen 'env runs' 'Heavy run now: env.' env "$T/none" env API_TOKEN=dummyvalue "$T/long.sh"
seen 'program runs' 'Heavy run now: long.sh.' long.sh "$T/none" "$T/long.sh" --password dummyvalue
seen 'script runs' 'Heavy run now: sh long.sh.' 'sh long.sh' "$T/none" sh "$T/long.sh" --password dummyvalue
seen 'sh -c runs' 'Heavy run now: sh.' sh "$T/none" sh -c '/bin/sleep 20; : --password dummyvalue'
seen 'env waits' 'Heavy run that waits too, not started: env.' 'env (waits)' "$T/mem90" env API_TOKEN=dummyvalue "$T/long.sh"
seen 'script waits' 'Heavy run that waits too, not started: sh long.sh.' 'sh long.sh (waits)' "$T/mem90" sh "$T/long.sh" --password dummyvalue
for c in 'API_TOKEN=dummyvalue/dummyvalue make' 'API_TOKEN=dummy/dummyvalue' '/x/make --password dummyvalue'; do   # one quoted word: no such program
  setup 10; gate run -- "$c" >/dev/null 2>&1; [ "$(cat "$T/heavy6.lock.holder")" = 'a command' ] && ok "one quoted word: stored without it" || no "quoted word: $(cat "$T/heavy6.lock.holder")"
done

# a missing, empty or cut filter: the hook lets the call through and says so on stderr, status says that nothing is held
mkdir -p "$T/kit/lib"; cp "$KIT/cpu-gate.sh" "$T/kit/"; good="$KIT/lib/cpu-gate.jq"; bad="$T/kit/lib/cpu-gate.jq"
for c in missing empty cut 'cut after the definitions'; do
  case "$c" in empty) : > "$bad" ;; cut) head -c 3000 "$good" > "$bad" ;; cut\ *) sed '/^(\.tool_input\.command/,$d' "$good" > "$bad" ;; esac
  setup 90; KIT="$T/kit" cmd 'make x' 2>"$T/err"; allowed && [ "$(wc -l < "$T/err")" = 1 ] && grep -q 'the hook holds nothing' "$T/err" && ok "filter $c: the call passes, one line on stderr" || no "filter $c, hook: $rc $out $(cat "$T/err")"
  setup 90; KIT="$T/kit" stat_ 2>"$T/err"; [ "$rc" = 1 ] && [ -z "$out" ] && grep -qE "cpu-gate.jq is (missing|empty or damaged), so the hook holds nothing" "$T/err" && ok "filter $c: status says the gate holds nothing" || no "filter $c, status: $rc $out $(cat "$T/err")"
done
cp "$good" "$bad"; setup 90; KIT="$T/kit" cmd 'make x' 2>"$T/err"; denied && [ ! -s "$T/err" ] && ok "a whole filter: held, nothing on stderr" || no "whole filter: $out $(cat "$T/err")"
setup 90; out="$(echo 'no json' | gate hook 2>"$T/err")"; rc=$?; allowed && [ ! -s "$T/err" ] && ok "an event that is no JSON passes: the filter is not blamed" || no "no JSON: $out $(cat "$T/err")"

# run: every variable the script sets, exported by the caller, reaches the command unchanged, also after a wait
names="$(grep -oE '(^|[^$A-Za-z0-9_{-])[A-Za-z_][A-Za-z0-9_]*=' "$KIT/cpu-gate.sh" | grep -oE '[A-Za-z0-9_]+' | cat - <(printf '%s\n' at b0 t0 p0 g L) | grep -vE '^(AGENT_.*|T|PATH|HOME|IFS)$' | sort -u)"
grep -qx since <<<"$names" && grep -qx MAX <<<"$names" && ok "the script sets $(wc -l <<<"$names") names" || no "names: $names"
setup 90 90 20; want="$(sed 's/$/=keep/' <<<"$names")"
# shellcheck disable=SC2046
got="$(export $(tr '\n' ' ' <<<"$want"); gate run -- env 2>&1 | grep '=keep$' | sort)"
[ "$got" = "$(sort <<<"$want")" ] && ok "run: the caller's exported variables reach the command unchanged" || no "run changed: $(comm -3 <(sort <<<"$want") <(echo "$got") | tr '\n' ' ')"
# a waiter that is killed frees the heavy-run lock
setup 10; "$T/bin/mem" 90; AGENT_CPU_MAX=100 sh "$KIT/cpu-gate.sh" run -- touch "$T/ran5" 2>/dev/null & runner=$!
command sleep 1; flock -n "$AGENT_HEAVY_LOCK" true && no "the run does not wait"; kill -KILL "$runner"; wait "$runner" 2>/dev/null; command sleep 4
flock -n "$AGENT_HEAVY_LOCK" true && [ ! -e "$T/ran5" ] && ok "a killed heavy run that waited frees its lock" || no "killed run keeps the lock"
unset AGENT_HEAVY_LOCK
