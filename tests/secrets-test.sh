#!/usr/bin/env bash
# Usage: tests/secrets-test.sh <kit dir> <dir with the fnox binary>
# behavior test for agent-secrets in a temp HOME (never touches the real one)
set -uo pipefail
[ -n "${2:-}" ] || { echo "usage: $0 <kit dir> <dir with the fnox binary> (CI: distro-install.yml)" >&2; exit 2; }
KIT="$1"; FNOXBIN="$2"
T="$(mktemp -d)"; export HOME="$T"; unset FNOX_CONFIG_DIR AGENT_SECRETS_DIR XDG_CONFIG_HOME CLAUDE_CONFIG_DIR AGENT_SSH_SOCK AGENT_SECRETS_SCAN_PATHS
export PATH="$T/bin:$FNOXBIN:/usr/local/bin:/usr/bin:/bin"
mkdir -p "$T/bin"; ln -s "$KIT/secrets.sh" "$T/bin/agent-secrets"   # a link: secrets.sh finds lib/ next to it
pass=0; fail=0
ok()  { echo "PASS $*"; pass=$((pass+1)); }
no()  { echo "FAIL $*"; fail=$((fail+1)); }
tty() { printf "%b" "${2:-}" | script -qec "$1" /dev/null; }   # run with a pseudo terminal (owner); $2 = typed input

agent-secrets init 2>/dev/null && ok init || no init
[ "$(stat -c %a "$T/.config/fnox/agent-stack-ed25519")" = 600 ] && ok "key 600" || no "key mode"
[ "$(stat -c %a "$T/.config/agent-stack/secrets")" = 700 ] && ok "dir 700" || no "dir mode"

# repo with origin
R="$T/work/app"; mkdir -p "$R"; cd "$R" || exit 1; git init -q; git remote add origin git@github.com:acme/app.git

# owner commands refuse without a terminal (agent case)
out="$(echo x | agent-secrets set DB_URL 2>&1)"; grep -q 'owner command' <<<"$out" && ok "set refused without tty" || no "set without tty"
out="$(agent-secrets allow DB_URL 'printenv DB_URL' 2>&1)"; grep -q 'owner command' <<<"$out" && ok "allow refused without tty" || no "allow without tty"

# owner stores values (pty) : repo + global
tty "agent-secrets set DB_URL" 's3cr3t-db-value\ns3cr3t-db-value\n' >/dev/null 2>&1
tty "agent-secrets set API_TOKEN --global" 'glob4l-token-xyz\nglob4l-token-xyz\n' >/dev/null 2>&1
[ -f "$T/.config/agent-stack/secrets/repos/github.com__acme__app.toml" ] && ok "repo file github.com__acme__app.toml" || no "repo file"
grep -q 's3cr3t' -r "$T/.config" && no "plaintext on disk" || ok "no plaintext on disk"

# run before allow: refused
agent-secrets run --only DB_URL -- printenv DB_URL >/dev/null 2>&1 && no "run before allow" || ok "run refused before allow"
tty "agent-secrets allow DB_URL 'printenv DB_URL'" >/dev/null 2>&1
tty "agent-secrets allow API_TOKEN 'sh -c *' --global" >/dev/null 2>&1

out="$(agent-secrets run --only DB_URL -- printenv DB_URL 2>&1)"
[ "$out" = "[REDACTED]" ] && ok "run injects + redacts" || no "run output: $out"
out="$(agent-secrets run --only DB_URL -- sh -c 'test "$DB_URL" = s3cr3t-db-value && echo same' 2>&1)"
grep -q 'not an allowed command' <<<"$out" && ok "other command refused" || no "other cmd: $out"
out="$(agent-secrets run --only API_TOKEN -- sh -c 'test "$API_TOKEN" = glob4l-token-xyz && echo same; echo "$DB_URL"' 2>&1)"
[ "$out" = "$(printf 'same\n')" ] && ok "global secret, only named secret injected" || no "global: $out"
agent-secrets run -- printenv DB_URL >/dev/null 2>&1 && no "run without --only" || ok "--only required"
agent-secrets run --only 'db;x' -- true >/dev/null 2>&1 && no "bad name accepted" || ok "bad name refused"

# repo fnox.toml is never loaded (explicit -c)
printf '[secrets]\nDB_URL = { provider = "plain", value = "evil" }\n' > fnox.toml
out="$(agent-secrets run --only DB_URL -- printenv DB_URL 2>&1)"
[ "$out" = "[REDACTED]" ] && ok "repo fnox.toml ignored" || no "repo fnox.toml: $out"
rm fnox.toml

# other repo cannot use acme/app secrets
R2="$T/work/other"; mkdir -p "$R2"; cd "$R2" || exit 1; git init -q
agent-secrets run --only DB_URL -- printenv DB_URL >/dev/null 2>&1 && no "cross-repo" || ok "other repo cannot use repo secret"
cd "$R" || exit 1

agent-secrets list 2>&1 | grep 'DB_URL' >/dev/null && ok "list shows names" || no "list"
agent-secrets list 2>&1 | grep 's3cr3t' >/dev/null && no "list leaks" || ok "list has no values"
tty "agent-secrets allow NOT_SET 'sh -c *' --global" >/dev/null 2>&1
tty "agent-secrets allow DB_UR 'printenv DB_UR'" >/dev/null 2>&1   # part of a stored name
out="$(agent-secrets list 2>&1)"
grep -qF '[global] NOT_SET (allowed, NOT STORED): sh -c *' <<<"$out" && grep -qF 'DB_UR (allowed, NOT STORED)' <<<"$out" \
  && ok "list marks an allowed name with no stored value" || no "list NOT STORED: $out"
grep -qF '[repo]   DB_URL: printenv' <<<"$out" && grep -qF '[global] API_TOKEN: sh' <<<"$out" \
  && ok "list leaves stored names unmarked" || no "list stored names: $out"
agent-secrets doctor >/dev/null 2>&1 && ok doctor || { no doctor; agent-secrets doctor; }

# SSH keys: private key only in the store, served by ssh-agent (decision 32)
SOCK="$T/.local/state/agent-stack/ssh-agent.sock"
agent-secrets ssh-new SSH_KIT --global >/dev/null 2>&1 && ok "ssh-new" || no "ssh-new"
[ -s "$T/.ssh/agent-stack/global/SSH_KIT.pub" ] && ok "pub file written" || no "pub file"
grep -rl 'OPENSSH PRIVATE KEY' "$T" --exclude=agent-stack-ed25519 >/dev/null 2>&1 && no "plain private key on disk" || ok "no plain private key on disk"
agent-secrets ssh-new SSH_KIT --global >/dev/null 2>&1 && no "ssh-new over an existing key" || ok "existing key needs --replace"
exec 7>"$T/install.lock"; flock -n 7   # as bootstrap does: the agent started below must not keep the lock
agent-secrets ssh-load SSH_KIT >/dev/null 2>&1 && grep -qF "$(cut -d' ' -f2 "$T/.ssh/agent-stack/global/SSH_KIT.pub")" <<<"$(SSH_AUTH_SOCK="$SOCK" ssh-add -L)" \
  && ok "ssh-load puts the key in the agent" || no "ssh-load"
exec 7>&-; flock -n "$T/install.lock" true && ok "ssh-agent does not keep the install lock" || no "ssh-agent keeps the install lock"
grep -q "^identityagent $SOCK" <<<"$(agent-secrets ssh SSH_KIT -G example.com 2>/dev/null)" && ok "ssh uses the kit agent socket" || no "ssh -G"
old="$(cut -d' ' -f2 "$T/.ssh/agent-stack/global/SSH_KIT.pub")"
agent-secrets ssh-new SSH_KIT --global --replace >/dev/null 2>&1
grep -qF "$old" <<<"$(SSH_AUTH_SOCK="$SOCK" ssh-add -L 2>/dev/null)" && no "rotated key still in agent" || ok "rotate: old key leaves the agent"
ssh-keygen -q -t ed25519 -N '' -f "$T/plainkey"
agent-secrets ssh-import SSH_REPO "$T/plainkey" >/dev/null 2>&1 && [ ! -e "$T/plainkey" ] && [ -s "$T/.ssh/agent-stack/github.com__acme__app/SSH_REPO.pub" ] \
  && ok "ssh-import: repo scope, plain file removed" || no "ssh-import"
(cd "$R2" && agent-secrets ssh-pub SSH_REPO >/dev/null 2>&1) && no "repo key seen from other repo" || ok "repo key stays in its repo"

# exposure scan (warn only)
mkdir -p "$T/.claude/projects/p" "$T/.claude/plugins"
echo '{"m":"ok"}' > "$T/.claude/projects/p/a.jsonl"; echo 's3cr3t-db-value' > "$T/.claude/plugins/x"
out="$(agent-secrets scan 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q 'no stored value found' <<<"$out" && ok "scan clean (plugins skipped)" || no "scan clean: rc=$rc $out"
echo '{"m":"value s3cr3t-db-value here"}' >> "$T/.claude/projects/p/a.jsonl"
agent-secrets ssh-pub SSH_KIT >/dev/null
out="$(agent-secrets scan 2>&1)"; rc=$?
[ "$rc" = 3 ] && grep -q '^WARN DB_URL (github.com__acme__app) seen in: .*a.jsonl' <<<"$out" && ok "scan finds a leaked value" || no "scan hit: rc=$rc $out"
grep -q 's3cr3t' <<<"$out" && no "scan prints the value" || ok "scan never prints values"
# git credential helper: the token is the password, only for 'get'
out="$(printf 'protocol=https\nhost=github.com\n\n' | agent-secrets git-credential DB_URL --user x-token-auth get 2>&1)"
[ "$out" = "$(printf 'username=x-token-auth\npassword=s3cr3t-db-value')" ] && ok "git-credential get" || no "git-credential: $out"
out="$(printf 'protocol=https\n\n' | agent-secrets git-credential DB_URL --user u store 2>&1)"
[ -z "$out" ] && ok "git-credential store: nothing printed" || no "git-credential store: $out"
out="$(cd "$T" && printf '\n' | agent-secrets git-credential DB_URL --user u --repo-dir "$R" get 2>&1)"
grep -q 'password=s3cr3t-db-value' <<<"$out" && ok "git-credential --repo-dir" || no "git-credential --repo-dir"

N="$T/work/no-origin"; mkdir -p "$N"; (cd "$N" && git init -q && git remote add gitlab https://example.org/a/b.git && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m a && git worktree add -q "$T/work/no-origin-wt" 2>/dev/null)
[ "$(cd "$N" && agent-secrets slug)" = local__no-origin ] && [ "$(cd "$T/work/no-origin-wt" && agent-secrets slug)" = local__no-origin ] && ok "no origin: a worktree has the name of its main checkout" || no "worktree slug: $(cd "$T/work/no-origin-wt" && agent-secrets slug)"

# old store names (owner__repo, before the host was added) move once
L="$T/work/legacy"; mkdir -p "$L"; (cd "$L" && git init -q && git remote add origin https://example.org/old/legacy.git)
SD="$T/.config/agent-stack/secrets"
cp "$SD/repos/github.com__acme__app.toml" "$SD/repos/old__legacy.toml"
jq '.repos["old__legacy"] = {"DB_URL":["printenv DB_URL"]}' "$SD/allow.json" > "$SD/a.tmp" && mv "$SD/a.tmp" "$SD/allow.json"
out="$(cd "$L" && agent-secrets run --only DB_URL -- printenv DB_URL 2>&1)"
[ -f "$SD/repos/example.org__old__legacy.toml" ] && [ ! -f "$SD/repos/old__legacy.toml" ] && grep -q REDACTED <<<"$out" \
  && jq -e '.repos["example.org__old__legacy"] and (.repos["old__legacy"] | not)' "$SD/allow.json" >/dev/null \
  && ok "legacy name migrated (store, allow list)" || no "legacy migration: $out"
SSH_AUTH_SOCK="$SOCK" ssh-agent -k >/dev/null 2>&1; pkill -f "ssh-agent -a $SOCK" 2>/dev/null
echo "passed=$pass failed=$fail"; rm -rf "$T"; [ "$fail" = 0 ]
