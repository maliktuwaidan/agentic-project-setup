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
)
for c in "${GENERIC[@]}"; do
  bgx "$c" ""; formof
  case "$out" in *"hides its exit code"*"For this command"*) no "parts offered: $c -> $out" ;; *"hides its exit code"*) [ -z "$form" ] && ok "generic: $c" || no "generic: $c -> $form" ;; *) no "generic, not refused: $c -> $out" ;; esac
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
  'deploy && job a; echo "exit $?"; cat calls | sort' 'set -o pipefail; job a | tee o.log; echo "exit $?"' '(deploy; job a) | tail -5' $'job a <<E | tail -5\nx; echo $HOME | cat\nE' $'deploy one\n# the job\njob a > o.log 2>&1\necho "exit $?"\ngrep -c nothing o.log'; do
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

echo "many heredoc starts stay fast"
rep() { local s; printf -v s '%*s' "$1" ''; printf '%s' "${s// /$2}"; }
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
