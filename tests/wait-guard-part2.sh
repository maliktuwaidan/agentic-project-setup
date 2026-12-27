# shellcheck shell=bash disable=SC2015,SC2016,SC2154
# Part 2 of wait-guard-test.sh (sourced: its run, deny, allow, bgx, formof, ok, no): no exact form on any doubt, the form next to its original, slow input.
echo "refused with the generic text: a form would run other commands or report another code"
GENERIC=(
  # pipefail would reach another pipeline, or something reads a status
  'set -e; job | tee a.log; deploy | tail -5'
  $'set -e\nls nofile 2>/dev/null | sort\ndeploy | tail -5'
  'set -o errexit; ls nofile | sort; deploy | tail -5'
  'ls nofile | sort; case $? in 0) echo fine;; *) echo ROLLBACK;; esac; deploy | tail -5'
  'ls nofile | sort; test "$?" = 0; deploy | tail -5'
  'trap "echo ERRTRAP" ERR; ls nofile | sort; deploy | tail -5'
  'ls nofile | sort; deploy | tail -5'
  'x=$(ls nofile | sort) && deploy | tail -5'
  'x="$(ls nofile | sort)" && deploy | tail -5'
  'x=`ls nofile | sort` && deploy | tail -5'
  '. ./env.sh; deploy | tail -5'
  'source env.sh && deploy | tail -5'
  'eval "$SETUP"; deploy | tail -5'
  '! job | tail -5'
  'job || true | tail -5'
  'for f in a b; do job $f; done | tail -5'
  # nested quotes: the echo is in an inner script
  'x="$(bash -c "job; echo $?")"'
  'echo "$(bash -c "job; echo $?")"'
  'echo "$(bash -c "job; echo $?; cat g.log")"'
  'echo "$(f $(g) "job; echo $?")"'
  'echo "`bash -c "job; echo $?"`"'
  $'bash -c $\'echo \\\'a\\\'\\njob\necho $?\ncat g.log\''
  # pipefail would fail a good run
  'yes | job | tail -5'
  'for f in g.log; do grep nothing $f; done | tail -5'
  'ls g.log | xargs grep nothing | tee o.txt'
  'timeout 5 grep nothing g.log | job | tail -5'
  'job | awk "{print; exit}" | tail -5'
  "job | sed '/done/q' | tail -5"
  # the echo prints another code than the job's
  'job || echo FAILED; echo "exit $?"'
  'job || true; echo "exit $?"'
  '{ job || true; }; echo "exit $?"'
  'job; if [ $? -ne 0 ]; then echo FAILED; fi; echo "exit $?"'
  'if job; then echo fine; fi; echo "exit $?"'
  'for i in 1 2; do job; done; echo "exit $?"'
  'job & wait; echo "exit $?"'
  $'job &\nwait\necho "exit $?"'
  'job; sleep 1; echo "exit $?"'
  'job; true; echo "exit $?"'
  'job; rm -f t; echo "exit $?"'
  '! job; echo "exit $?"'
  'job | tail -5 && echo ok; echo "exit $?"'
  'job | python3 parse.py; echo "exit $?"'
  'job; st="$?"; echo "exit $?"'
  'job; st=$?; echo "exit $?"'
  'job; declare st="$?"; echo "exit $?"'
  # rc is taken, a trap reads the code, or the heredoc has no end
  'readonly rc=5; job; echo "exit $?"'
  "trap 'echo \"trap \$?\"' EXIT; job; echo \"exit \$?\""
  $'cat <<EOF\njob\necho $?'
  # outside the small allowed shape, even where a form could be right
  $'job <<E\nx\nE\necho "exit $?"' $'job <<E | tail -5\nx $(ls nofile | sort)\nE' $'job <<\'E\' 2>&1 | tee o.log\nx\nE' 'job <<< "x"; echo "exit $?"'
  $'# the job\njob\necho "exit $?"' $'job;# note\necho "exit $?"; cat g.log' $'job; echo "exit $?"\n# the end\ncat g.log'
  '(deploy; job) | tail -5' '(job); echo "exit $?"' '{ job; } > o.log; echo "exit $?"' '((1 << 2)); job | tail -5' 'job {a,b}; echo "exit $?"' 'f() { ls nofile | sort; }; f | tail -5'
  $'job 2>&1 |\n  tee o.log; echo "exit $?"' $'job \\\n  | tee o.log' 'job |& tee o.log' 'job & deploy | tail -5' $'job | tail -5 &&\ndeploy; echo "exit $?"'
  'if job; then echo ok; fi > o.log; echo "exit $?"' 'for i in 1 2; do job $i; done > o.log 2>&1; echo "exit $?"' 'time job; echo "exit $?"' '[[ -n x ]] && job; echo "exit $?"'
  'command eval "ls nofile | sort"; deploy | tail -5' '"set" -e; job; deploy | tail -5' '>/dev/null set -e; job; deploy | tail -5' 'A=1 2>/dev/null set -e; job; deploy | tail -5' 'A=1> f set -e; job; deploy | tail -5' 'A=/x "eval" "$B"; deploy | tail -5' '$X; deploy | tail -5' 'exec 2>&1; job | tail -5'
  'IFS=3; job; echo "exit $?"' 'job; echo "$_ $?"' 'export SHELLOPTS; job | tail -5' 'job; echo "\$? $?"' 'job "${x:-$(deploy)}"; echo "exit $?"'
  # filters that may stop early, read a file of their own or end with a code of their own
  'job | tail -5 g.log' 'job | sed -f s.sed' 'job | sort -c | tail -5' 'job | tail -5 | cut -c1-9' 'nice grep nothing g.log | tail -5'
  # the statement before the echo is not the job
  'job; end=$(date +%s); echo "exit $?"' 'job; end=5; echo "exit $?"' 'x=$(job); echo "exit $?"' 'export X=$(job); echo "exit $?"' 'export X=5; echo "exit $?"' 'A=1 B="x y"; echo "exit $?"' 'job; set -o pipefail; echo "exit $?"'
  # a word that is no command name, after a set -o pipefail that does not lead
  $'cd .\nset -o pipefail\n[ -f g.log ]; echo "exit $?"'
  # another $?, also in single quotes: the inner echo already lost the code
  "bash -c 'job; echo \$?'; echo \$?" "bash -c 'job; echo \${?}'; echo \$?" "bash -c 'job; echo \$?' | tail -5" "job; echo \$?; grep '\$?' g.log"
  # quoted text that may hide a code of its own: an operator in it
  "bash -c 'job | tail -5'; echo \"exit \$?\"" 'bash -c "job | tail -5"; echo "exit $?"' "bash -c 'job || true'; echo \$?" "bash -c 'job; true'; echo \$?" $'bash -c \'job\ntrue\'; echo $?' "sh -c 'job & wait'; echo \$?"
  "bash -c '! job'; echo \$?" "let 'x=a[\$(ls nofile)]'; deploy | tail -5" "test -v 'a[\`ls nofile\`]'; deploy | tail -5" 'job "a > b"; echo $?' 'job "it'"'"'s"; echo $?' 'job "a \"b\""; echo $?' "job '\$X'; echo \$?" 'job "a|b" | tail -5'
)
for c in "${GENERIC[@]}"; do
  bgx "$c" ""; formof
  case "$out" in *"hides its exit code"*"For this command"*) no "parts offered: $c -> $out" ;; *"hides its exit code"*) [ -z "$form" ] && ok "generic: $c" || no "generic: $c -> $form" ;; *) no "generic, not refused: $c -> $out" ;; esac
done

echo "an error inside safe() is still a refusal, with the generic text"
for f in true false; do
  out="$(jq -nc --argjson f $f '{tool_name:"Bash",tool_input:{command:"sleep 90; job; echo $?",run_in_background:$f}}' |
    python3 -c 'import sys; exec(open(sys.argv[1]).read().replace("\nmain()\n", "\ndef safe(cmd): raise TypeError\nmain()\n"))' "$KIT/wait-guard.py")"
  case "$out" in *"safe form"*) no "safe() raises, background $f: a form $out" ;; *'"deny"'*"hides its exit code"*) ok "safe() raises, background $f: refused" ;; *) no "safe() raises, background $f: let through $out" ;; esac
done

echo "the form next to its original: the same commands run, the job's own exit code"
mkdir "$T/run"
cat > "$T/run/lib" <<'EOF'
cd "$W" || exit 99
job() { echo "job $*" >> calls; cat > /dev/null; echo out; return "$N"; }
deploy() { echo "deploy $*" >> calls; }
EOF
runs() { : > "$T/run/calls"; W="$T/run" N="$2" bash -c "$(cat "$T/run/lib")"$'\n'"$1" > "$T/run/out" 2>&1 < /dev/null; code=$?; calls="$(cat "$T/run/calls")"; }
for c in 'job a; echo "exit $?"' 'cd . && job a > o.log 2>&1; echo "exit $?"; tail -5 o.log' 'job a 2>&1 | tee o.log' 'cd . && job a 2>&1 | tail -5' 'deploy; job a | sort | tail -5; echo "exit $?"' \
  'deploy && job a; echo "exit $?"; cat calls | sort' 'set -o pipefail; job a | tee o.log; echo "exit $?"' 'X="a b" Y=1; export X; X=2 job "$X" "*.log" < /dev/null | tee -a "o.log" | tail -n 5 2>&1' 'job "a, b: $X ${X}" '"'d=e/f *.x'"' &> o.log; echo "it'"'"'s; a | b (${X}) $?s"' $'deploy one\n\njob a > o.log 2>&1\necho "exit $?"\ngrep -c nothing o.log'; do
  bgx "$c" ""; formof
  for n in 0 3; do
    runs "$c" "$n"; was="$calls"; runs "$form" "$n"
    [ -n "$form" ] && [ -n "$calls" ] && [ "$calls" = "$was" ] && [ "$code" = "$n" ] && ok "same commands, exit $n: $form" || no "exit $n: $c -> $form -> ($code) $calls, was $was"
  done
done

echo "timeout with a long option and its value apart"
allow 'timeout --signal INT 30 tail -f a'
allow 'timeout --kill-after 5 --signal INT 30 tail -f a'
deny 'timeout --signal INT 90 tail -f a'
deny 'timeout --signal=INT 90 tail -f a'

echo "a tail that only takes the output of another command is no wait"
for c in 'tail -5 $(ls -F d)' 'tail -5 $(cat -f x)' 'tail -5 <(sort -f x)' 'tail -5 `ls -F d`' 'tail -5 $(ls -F $(cat -f x))' 'tail -5 $(ls -F d | head -1)'; do allow "$c"; done
for c in 'tail -f $(ls d)' 'tail $(ls -t d) -f' 'tail -5 <(sort x) --follow' 'x=$(cd d; tail -f g.log)'; do deny "$c"; done

echo "kills and waits that match a process by text: refused in the main session and in a subagent, in both modes"
BYTEXT=(
  'until ! pgrep -f "make gate" >/dev/null; do sleep 5; done' 'while pgrep -f x; do sleep 1; done' 'while /usr/bin/pgrep -af x; do sleep 1; done' 'while pgrep -lf x; do sleep 1; done'
  'while pgrep -fl x; do sleep 1; done' 'while pgrep --full x; do sleep 1; done' 'while sudo -n pgrep -u me -f x; do sleep 1; done' 'while timeout 5 pgrep -f x; do sleep 1; done' 'while rtk pgrep -f x; do sleep 1; done'
  "timeout 170 sh -c 'until ! pgrep -f x; do sleep 1; done'" 'bash -lc "while pgrep -f x > /dev/null; do sleep 1; done"' 'while true; do pgrep -f x || break; sleep 2; done' 'for i in 1 2 3; do pgrep -f x || break; sleep 2; done'
  'while [ -n "$(pgrep -f x)" ]; do sleep 1; done' 'while [ `pgrep -f x | wc -l` -gt 0 ]; do sleep 1; done' $'while pgrep -f x\ndo\n  for i in 1 2; do echo $i; done\n  sleep 1\ndone' 'for i in 1 2; do until ! pgrep -f x; do sleep 1; done; done'
  "while sleep 1; do bash -c 'pgrep -f x' || break; done" 'echo wait; until [ -z "$(sudo pgrep -f x | head -1)" ]; do sleep 1; done; echo ok'
  'pkill -f x' 'pkill -9 -f x' 'pkill -ef x' 'pkill --full x' 'pkill --signal KILL -f x' 'pkill x -f' 'pkill -"$SIG" x' 'pkill -$OPTS x' 'sudo pkill -f x' 'sudo -u me pkill -f x' 'timeout -k 5 5 pkill -f x' 'rtk pkill -f x' 'A=1 B="x y" pkill -f x'
  'make; pkill -f x' 'make && pkill -f x' 'make | pkill -f x' 'x=$(pkill -f x)' 'echo "$(pkill -f x)"' 'echo `pkill -f x`' "sh -c 'pkill -f x'" "bash -c 'make; pkill -f \"a b\"'" 'if pkill -f x; then echo y; fi' '(pkill -f x)' '{ pkill -f x; }' 'stop() { pkill -f x; }; stop'
  'pkill -f x >/dev/null 2>&1 || true' '2>/dev/null pkill -f x' $'cd a\npkill -f x' $'pkill \\\n  -f x' '"pkill" -f x' "eval 'pkill -f x'" "trap 'pkill -f x' EXIT" 'env A=1 nohup /usr/bin/pkill -f x &' 'pkill -P 1 -f x' 'pkill --inverse -P $$ -f x' 'pkill -STOP server -f'
  $'cat > a <<EOF\nx\nEOF\npkill -f x' 'case $1 in a) pkill -f x ;; esac' 'echo hi # it'"'"'s'$'\npkill -f x'
  'killall node' 'killall -9 node' 'sudo killall node' '/usr/bin/killall node' 'make; killall node' "sh -c 'killall node'"
  'kill $(pgrep -f x)' 'kill -9 $(pgrep -f x)' 'kill "$(pgrep -f x | head -1)"' 'kill `pgrep -f x`' 'sudo kill $(pgrep -af x | cut -d" " -f1)' 'pgrep -f x | xargs kill' 'pgrep -f x | xargs -r -n 1 kill -9' 'pgrep -f x | grep -v 5 | sudo xargs kill' $'pgrep -f x |\n  xargs kill'
  'p=$(pgrep -f x); kill $p' 'p=$(pgrep -f x) && kill -9 "${p}"' 'for p in $(pgrep -f x); do kill $p; done' 'pgrep -f x | while read -r p; do kill "$p"; done' 'p=($(pgrep -f x)); kill "${p[@]}"'
)
bytext() { [ "$rc" = 0 ] && jq -e '.hookSpecificOutput | .hookEventName == "PreToolUse" and .permissionDecision == "deny" and (.permissionDecisionReason | contains("by text"))' <<<"$out" >/dev/null; }
for c in "${BYTEXT[@]}"; do
  run "$c"; bytext && ok "by text: $c" || no "by text: $c -> ($rc) $out"
  run "$c" '"agent_id":"a1"'; bytext && ok "by text, subagent: $c" || no "by text, subagent: $c -> ($rc) $out"
done
BG='"agent_id":"a1","tool_input":{"command":"pkill -f x; echo $?","run_in_background":true}'
run x "$BG"; bytext && ok "by text, background subagent" || no "by text, background subagent: $out"
run x "${BG#*,}"; bytext && grep -q 'hides its exit code' <<<"$out" && ! grep -q 'safe form' <<<"$out" && ok "by text and a masked code: both, no form" || no "both texts: $out"
run 'pkill -f x; sleep 90'; bytext && denied && ok "by text and a wait: both texts" || no "both texts: $out"
allow 'pkill -f x' '' AGENT_WAIT_GUARD=0
echo "no match by text, or only a mention"
for c in 'pgrep -f x' 'pgrep -af x | head -3' 'pgrep -f x; sleep 5' 'for h in a b; do pgrep -f $h; done; sleep 5' 'while pgrep -x make; do sleep 1; done' 'while pgrep -u fred make; do sleep 1; done' 'while kill -0 "$pid"; do sleep 1; done' \
  'pkill node' 'pkill -x node' 'pkill -9 node' 'pkill -TERM -x node' 'pkill -USR1 nginx' 'pkill -ufred node' 'pkill -P $$ -f x' 'pkill -P 123 -f x' 'pkill -P123 -f x' 'pkill -fP "$pid" x' 'pkill --parent=$pid -f x' 'pkill --parent $! -f x' 'pkill -g "$pgid" -f x' 'pkill -s 77 -f x' 'pkill -F app.pid -f x' 'pkill --pidfile "$f" -f x' \
  "git commit -m 'never pkill -f x; killall y'" 'git commit -m "docs: pkill -f x; killall y"' 'echo "pkill -f x"' "grep -rn 'pkill -f' docs" 'grep -c killall f' $'cat > n.md <<EOF\npkill -f x\nEOF' $'git commit -m "$(cat <<\'EOF\'\ndon\'t\npkill -f x\nEOF\n)"' 'make # pkill -f x' 'man pkill' 'man killall' 'command -v killall' 'which killall' 'type pkill killall' 'sudo -n which killall' \
  "ssh host 'pkill -f x'" 'ssh -p 22 host pkill -f x' 'ssh host "while pgrep -f x; do sleep 1; done"' "timeout 9 ssh host 'killall node'" 'docker exec app pkill -f x' 'kill $(cat app.pid)' 'kill $(pgrep -x app)' 'pgrep -f x; kill "$pid"' 'kill -0 $(pgrep -f x)' 'p=$(pgrep -f x); ps -p $p' 'a=(pkill -f x)' 'a=( killall x )' 'rg "a|pkill -f" d' 'killall -l' 'x="a;killall b"'; do
  allow "$c" '"agent_id":"a1"'
done

echo "glued redirects and other repeats: refused in time"
rep() { local s; printf -v s '%*s' "$1" ''; printf '%s' "${s// /$2}"; }
quick() { # quick <text wanted in the refusal, "" for none> <background> <command>
  jq -nc --rawfile c <(printf '%s' "$3") --argjson f "$2" '{tool_name:"Bash",tool_input:{command:$c,run_in_background:$f}}' > "$T/in.json"
  local a ms; a=$(date +%s%N); out="$(timeout 5 python3 "${GUARD:-$KIT/wait-guard.py}" < "$T/in.json")"; ms=$((($(date +%s%N) - a) / 1000000))
  [ $ms -lt "${MS:-1000}" ] && { [ -n "$1" ] && grep -q "$1" <<<"$out" || [ -z "$1$out" ]; } && ok "${#3} bytes of '${3:0:30}': $ms ms" || no "${#3} bytes of '${3:0:30}': $ms ms ${out:0:80}"
}
for n in 26 200 480; do
  for c in "job | tail -5 $(rep $n '>a1') !; echo \$?" "job $(rep $n '>a1') | tail -5; echo \$?" "job | tail -5$(rep $n '>a1'); echo \$?" "job | tail -5 $(rep $((n / 2)) ' 2>a1>') x; echo \$?" "job | tee $(rep $n '2>a1') x; echo \$?" "job \"$(rep $n '$aa')!\"; echo \$?"; do quick 'hides its exit code' true "$c"; done
done
quick 'hides its exit code' true "$(rep 1900 '(echo $?>a ')"$'\nmake; echo $?'
quick 'hides its exit code' true "$(rep 1600 '(echo $?>>f ')"$'\nmake; echo $?'
quick 'hides its exit code' true "$(rep 1400 'echo $?>>f ; ')"$'\nmake; echo $?'
quick '' false "$(rep 1800 'while ;do ')"
quick '' false "$(rep 9900 $'#\n')"
quick 'by text' false "$(rep 9000 '$(')pkill -f x"
quick 'by text' false "$(rep 2500 'a=$(b) "c" ')"$'\npkill -f x'
quick 'by text' false "pkill -f $(rep 6000 '-P ')"
echo "a pattern in safe() that still explodes ends by its CPU limit, still refused"
python3 -c 'import sys; print(open(sys.argv[1]).read().replace("\nmain()\n", "\ndef safe(cmd): re.fullmatch(\"(?:a|a)*b\", \"a\" * 60)\nmain()\n"))' "$KIT/wait-guard.py" > "$T/slow.py"
GUARD="$T/slow.py" MS=4000 quick 'hides its exit code' true 'job; echo $?'

echo "many heredoc starts stay fast"
cpp="$(rep 1150 $'std::cout << a << b << "\\n";\n')"
many="$(for i in $(seq 3000); do printf '<<E%s ' "$i"; done)"
for c in "cat $(rep 7500 '<<E ')" "$(rep 3000 $'x <<E y\n')" "$(rep 3000 $'x <<E\nE\n')" "g++ -x c++ - <<< '$cpp'" $'cat > a.cc <<\'EOF\'\n'"$cpp"$'\nEOF\n' "$many" "$(rep 20000 $'\n')("; do
  for end in '; make; echo "exit $?"' '; make | tee f' '; sleep 90'; do
    case "$end" in *sleep*) f=false ;; *) f=true ;; esac
    jq -nc --rawfile c <(printf '%s%s' "$c" "$end") --argjson f $f '{tool_name:"Bash",tool_input:{command:$c,run_in_background:$f}}' > "$T/in.json"
    a=$(date +%s%N); out="$(python3 "$KIT/wait-guard.py" < "$T/in.json")"; ms=$((($(date +%s%N) - a) / 1000000))
    [ $ms -lt 1000 ] && grep -q '"deny"' <<<"$out" && ok "${#c} bytes of '${c:0:12}'$end: $ms ms" || no "${#c} bytes of '${c:0:12}'$end: $ms ms ${out:0:80}"
  done
done
