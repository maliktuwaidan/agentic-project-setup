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
echo "a malformed \$'...' escape never crashes the guard into an allow (2026-12-21)"
deny "cat .ssh/id_ed25519 \$'\\x'" "$H"
deny "cat .ssh/id_ed25519; echo \$'\\xZZ'" "$H"
deny "cat .env \$'a\\x'"
deny "cat .ssh/id_ed25519 # \$'\\x'" "$H"
deny "cat .ssh/id_ed25519 \$'\\u' \$'\\U' \$'\\c'" "$H"
deny "cat .ssh/id_ed25519 \$'\\U110000' \$'\\uD800'" "$H"
allow "printf \$'\\x' \$'\\xZZ' \$'\\u' \$'\\U110000'"
python3 - "$KIT" <<'PY' && ok "an exception in the \$'...' rewrite keeps the old cut" || no "an exception in the \$'...' rewrite escapes cuts()"
import sys; sys.path.insert(0, sys.argv[1]); import secret_guard_shell as s
def boom(*a): raise ValueError("boom")
for f in ("ansi", "plain", "unescape", "loose", "subs"):
    keep = getattr(s, f, None); setattr(s, f, boom)
    try: assert any(w[:2] == ["cat", ".ssh/id_ed25519"] for w in s.cuts("cat .ssh/id_ed25519 $'\\x2e'")), f
    finally: setattr(s, f, keep)
PY
echo "\$'...' decodes \\u, \\U and \\cX as bash 5.2 does (2026-12-21)"
deny "cat \$'\\u002essh/id_ed25519'" "$H"
deny "cat \$'\\U0000002essh/id_ed25519'" "$H"
python3 - "$KIT" <<'PY' && ok "\\u, \\U, \\cX and a lone \\x decode as in bash" || no "\\u, \\U, \\cX or a lone \\x decode unlike bash"
import sys; sys.path.insert(0, sys.argv[1]); import secret_guard_shell as s
r = s.ANSI.sub(s.plain, r"$'\u002e\U0000002e\cA\c?\x\xZZ\u'")
assert r == "'..\x01\x7f\\x\\xZZ\\u'", r
PY
echo "a NUL decoded in \$'...' ends the word, as in bash (2026-12-21)"
deny "cat \$'\\x2essh/id_ed25519\\0junk'" "$H"
deny "cat \$'.ssh/id_ed25519\\x00junk'" "$H"
deny "cat \$'.ssh/id_ed25519\\c@junk'" "$H"
deny "cat \$'.ssh/id_ed25519\\u0000junk'" "$H"
echo "\$'...' is decoded where ansi() loses the context too (2026-12-21)"
deny "true # it's"$'\n'"cat \$'\\x2essh/id_ed25519' # '" "$H"
deny "cat <<EOF"$'\n'"it's"$'\n'"EOF"$'\n'"cat \$'\\x2essh/id_ed25519' # '" "$H"
deny "echo \"\`cat \$'\\x2essh/id_ed25519'\`\"" "$H"
deny "echo \"\$(case a in a) cat \$'\\x2essh/id_ed25519';; esac)\"" "$H"
deny "cat \${x:-\$'\\x2eenv'}"
deny "echo '\$'; cat \$'\\x2eenv' # it's"
echo "<> opens its target for reading too (2026-12-21)"
deny 'cat <> .ssh/id_ed25519' "$H"
deny 'cat 0<>.ssh/id_ed25519' "$H"
echo "the raw text is judged first; an error judging one reading skips only that reading (2026-12-21)"
guard() { env HOME="$H" CLAUDE_CONFIG_DIR= CLAUDE_PROJECT_DIR="$PR" python3 - "$KIT" "$H" "$PR"; }
guard <<'PY' && ok "an error judging the decoded reading keeps the raw deny" || no "an error judging the decoded reading stops the raw judgment"
import importlib.util as u, sys; sys.path.insert(0, sys.argv[1])
s = u.spec_from_file_location("g", sys.argv[1] + "/secret-guard.py"); g = u.module_from_spec(s); s.loader.exec_module(g)
keep = g.found
def found(p, *a):
    if p.endswith("/A"): raise RecursionError(p)
    return keep(p, *a)
g.found = found
assert g.check("echo $'\\x41'; cat .ssh/id_ed25519", sys.argv[2], g.rules())
PY
echo "a deep glob or a brace bomb is checked in time, never fails open (2026-12-21)"
fast() { s=$(date +%s%N); run "$1" "${3-$H}"; ms=$(( ($(date +%s%N) - s) / 1000000 )); denied && [ "$ms" -lt 2000 ] && ok "$2 denied in $ms ms" || no "$2: $ms ms -> ($rc) ${out:0:200}"; }
fast "echo '/zz$(printf '/?%.0s' $(seq 1200))'; cat .ssh/id_ed25519" "1200 /? components"
fast "echo \$'/zz$(printf '/\\x3f%.0s' $(seq 1200))'; cat .ssh/id_ed25519" "1200 escaped /? components"
fast "echo '$(printf '{,}%.0s' $(seq 23))'; cat .ssh/id_ed25519" "23 {,} groups"
fast "echo '$(printf '{a,%.0s' $(seq 23))b$(printf '}%.0s' $(seq 23))'; cat .ssh/id_ed25519" "23 nested {a, groups"
fast "echo \$'$(printf '\\x7b,\\x7d%.0s' $(seq 24))'; cat .ssh/id_ed25519" "24 escaped {,} groups"
echo "1000 brace groups (Python's recursion limit) are judged as written, the command after them still judged (2026-12-21)"
fast "echo '$(printf '{,}%.0s' $(seq 1000))'; cat .ssh/id_ed25519" "1000 {,} groups"
fast "echo '$(printf '{,}%.0s' $(seq 1000))'; cat .env" "1000 {,} groups, then .env" ""
fast "echo \"\$(echo '$(printf '{,}%.0s' $(seq 1000))'; cat .ssh/id_ed25519)\"" "1000 {,} groups inside \"\$(...)\""
echo "a mid-word \$'...' (after /, }, ., a letter) is decoded context-free too (2026-12-21)"
deny "true # it's"$'\n'"cat ~/\$'\\x2essh'/id_ed25519 # '" "$H"
deny "echo \"\`cat ~/\$'\\x2essh'/id_ed25519\`\"" "$H"
deny "echo \"\$(case a in a) cat ~/\$'\\x2essh'/id_ed25519;; esac)\"" "$H"
deny "true # it's"$'\n'"cat \${HOME}\$'/\\x2essh/id_ed25519' # '" "$H"
deny "cat <<EOF"$'\n'"it's"$'\n'"EOF"$'\n'"cat ~/\$'\\x2essh'/id_ed25519 # '" "$H"
deny "true # it's"$'\n'"cat .\$'env' # '"
echo "a check over the time budget denies, never fails open at the hook timeout (2026-12-21)"
guard <<'PY' && ok "a 2 s check under a 1 s budget denies" || no "a 2 s check under a 1 s budget did not deny"
import importlib.util as u, io, json, sys, time; sys.path.insert(0, sys.argv[1])
s = u.spec_from_file_location("g", sys.argv[1] + "/secret-guard.py"); g = u.module_from_spec(s); s.loader.exec_module(g)
g.BUDGET, g.check = 1, lambda *a: time.sleep(2)
sys.stdin, out = io.StringIO(json.dumps({"tool_name": "Bash", "tool_input": {"command": "ls"}, "cwd": "/"})), io.StringIO()
sys.stdout, t = out, time.time()
g.main()
sys.stdout = sys.__stdout__
o = json.loads(out.getvalue())["hookSpecificOutput"]
assert o["permissionDecision"] == "deny" and "in time" in o["permissionDecisionReason"] and time.time() - t < 1.9, o
PY
echo "an error while judging denies, never skips the rest of the command (2026-12-21)"
guard <<'PY' && ok "an error judging every reading denies from main()" || no "an error judging every reading did not deny"
import importlib.util as u, io, json, sys; sys.path.insert(0, sys.argv[1])
s = u.spec_from_file_location("g", sys.argv[1] + "/secret-guard.py"); g = u.module_from_spec(s); s.loader.exec_module(g)
def found(*a): raise RecursionError("deep")
g.found = found
sys.stdin, out = io.StringIO(json.dumps({"tool_name": "Bash", "tool_input": {"command": "cat x"}, "cwd": "/"})), io.StringIO()
sys.stdout = out
g.main()
sys.stdout = sys.__stdout__
o = json.loads(out.getvalue())["hookSpecificOutput"]
assert o["permissionDecision"] == "deny" and "could not check" in o["permissionDecisionReason"], o
PY
