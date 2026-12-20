# secret-guard-shell-cases: shell-syntax cases of tests/secret-guard-test.sh (redirects, quoting, ssh chains), split
# out for the file-size limit. Sourced by it: uses its fake HOME ($H), project and its run/deny/allow helpers.
echo "an N> redirect is no search root or word: same decision as without it (2026-12-21)"
deny 'grep -r BEGIN 2>/dev/null' "$H"
deny 'grep -rn BEGIN 2>&1 | head' "$H"
deny 'grep -r BEGIN 1>/tmp/o' "$H"
deny 'grep -r BEGIN &>/tmp/o' "$H"
deny 'grep -r BEGIN 2>/dev/null 1>&2' "$H"
deny 'rg PRIVATE 2>/dev/null' "$H"
deny 'ag PRIVATE 2>/dev/null' "$H"
deny 'cd ~ && rg -l PRIVATE 2>/dev/null | head'
deny 'find . -name "id_*" -exec cat {} + 2>/dev/null' "$H"
deny 'tar czf /tmp/h.tgz . 2>/dev/null' "$H"
allow 'grep -rn TODO 2>/dev/null'
allow 'grep -r TODO ./app 2>/dev/null'
allow 'rg PRIVATE src 2>&1 | head'
deny 'grep -r BEGIN {e}>/dev/null' "$H"
deny 'grep -r BEGIN </dev/null' "$H"
deny 'grep -r BEGIN <<< x' "$H"
deny 'rg PRIVATE < /dev/null' "$H"
deny 'grep < .ssh/id_ed25519 BEGIN' "$H"
deny 'find . -name id_ed25519 </dev/null | xargs cat' "$H"
allow 'grep -r TODO ./app </dev/null'
echo "ANSI-C quoting \$'...' is one word, its escapes decoded (2026-12-21)"
deny "ls \$'\\'' ; cat .ssh/id_ed25519" "$H"
deny "ls \$'\\'' ; cat .ssh/id_ed25519 ; echo \\'' '" "$H"
deny "ls \$'\\\\\\'' ; cat .ssh/id_ed25519 ; echo \\'' '" "$H"
deny "echo \"\$(ls \$'\\'' ; cat .ssh/id_ed25519 ; echo \\'' ')\"" "$H"
deny "ls \$'\\'' ; cat .ssh/id_ed25519 ; echo '" "$H"
deny "cat \$'.ssh/id_ed25519'" "$H"
deny "cat \$'\\x2essh/id_ed25519'" "$H"
allow "printf \$'a\\tb\\n'"
allow "echo \$'it\\'s' && cat README.md"
allow "echo \"\$'\"; cat README.md"
echo "a # inside \${...} or a here-doc body starts no comment (2026-12-21)"
deny 'echo ${x# }$(cat .ssh/id_ed25519)' "$H"
deny 'ls ${x# }$(cat .ssh/id_ed25519)' "$H"
deny 'ls <<EOF'$'\n''a # $(cat .ssh/id_ed25519)'$'\n''EOF' "$H"
echo "a long ssh h ssh h ... chain is checked in time (2026-12-21)"
c="$(printf 'ssh h %.0s' $(seq 1370))cat .ssh/id_ed25519"; s=$(date +%s%N); run "$c" "$H"; ms=$(( ($(date +%s%N) - s) / 1000000 ))
denied && [ "$ms" -lt 2000 ] && ok "ssh chain of ${#c} bytes denied in $ms ms" || no "ssh chain of ${#c} bytes: $ms ms -> ($rc) ${out:0:200}"
