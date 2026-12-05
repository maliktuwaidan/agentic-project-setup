#!/usr/bin/env bash
# agent-guard: Claude Code PreToolUse hook for Bash. Blocks command shapes that permission
# rules cannot see, so git and gh can run without prompts while the rest stays sandboxed.
#
# Why a hook: deny rules match the command after a leading VAR=value is stripped, so
# 'LEFTHOOK=0 git commit' or 'GIT_CONFIG_COUNT=1 ... git commit' pass them. The hook sees
# the full text. Commands that run outside the sandbox (git push/fetch/pull/clone/ls-remote,
# gh, through rtk too) can read any file the user can, so their path and file arguments are
# checked here: they must stay inside the project.
#
# Input: hook JSON on stdin. Exit 2 + stderr = block (the agent sees the reason). Exit 0 = no opinion.
set -uo pipefail

input="$(cat)"
cmd="$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)" || exit 0
[ -n "$cmd" ] || exit 0
cwd="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)"; [ -n "$cwd" ] || cwd="$PWD"
root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$cwd")"
root="$(realpath -m -- "$root")"

block() { printf 'agent-guard: blocked: %s. Do not work around it; tell the owner if the task needs it.\n' "$1" >&2; exit 2; }

# ---------- 1. anywhere in the command ----------
grep -Eq '(^|[[:space:];&|(`])(GIT_[A-Z0-9_]*|LEFTHOOK[A-Z0-9_]*|FNOX_[A-Z0-9_]*)=' <<<"$cmd" \
  && block "GIT_*, LEFTHOOK* and FNOX_* variables change hooks, git config or the secret store"
grep -Eq -- '--no-verify' <<<"$cmd" && block "--no-verify skips the secret scan"
grep -Eq 'core\.(hooksPath|sshCommand|fsmonitor|pager|editor|askPass|gitProxy)|credential\.helper|insteadOf' <<<"$cmd" \
  && block "git settings that run programs or redirect remotes"
grep -Eq '(^|[^[:alnum:]_.-])git([[:space:]]+(-C[[:space:]]+[^[:space:]]+|--[a-z-]+(=[^[:space:]]*)?|-[a-zA-BD-Z]))*[[:space:]]+(config|-c)([[:space:]]|$)' <<<"$cmd" \
  && block "git config and git -c are owner only"

# ---------- 2. per segment: commands that run outside the sandbox ----------
inside() { # inside <path>: true when the path resolves inside the project
  local p="$1" r
  case "$p" in *'~'*|*'$'*|*'`'*) return 1 ;; esac
  case "$p" in /*) r="$p" ;; *) r="$cwd/$p" ;; esac
  r="$(realpath -m -- "$r" 2>/dev/null)" || return 1
  case "$r/" in "$root"/*) return 0 ;; *) return 1 ;; esac
}
unquote() { sed -E "s/^[\"']//; s/[\"']\$//" <<<"$1"; }

while IFS= read -r seg; do
  # drop leading VAR=value words and an rtk prefix (the RTK hook rewrites git/gh to 'rtk git/gh')
  seg="$(sed -E 's/^[[:space:]]*//; s/^([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*//; s/^rtk[[:space:]]+//' <<<"$seg")"
  case "$seg" in
    git[[:space:]]*)
      grep -Eq -- '--no-index|--upload-pack|--receive-pack|--exec([=[:space:]]|$)|--template' <<<"$seg" \
        && block "git options that read outside the repo or run programs"
      if grep -Eq '^git[[:space:]]+(push|fetch|pull|clone|ls-remote|remote|submodule)([[:space:]]|$)' <<<"$seg"; then
        grep -Eq '(^|[[:space:]])-u([[:space:]]|$)' <<<"$seg" && ! grep -Eq '^git[[:space:]]+push' <<<"$seg" \
          && block "git -u (upload-pack) runs a program"
        grep -Eq '\$|~|`|(^|[[:space:]=])["'"'"']?(/|\.\./)' <<<"$seg" \
          && block "git network commands with local paths or variables (run outside the sandbox)"
      fi
      ;;
    gh[[:space:]]*)
      grep -Eq '^gh[[:space:]]+(auth[[:space:]]+(token|login|logout|refresh|switch|setup-git)|extension|ext|alias|ssh-key|gpg-key|gist|secret|variable|codespace|cs|attestation)([[:space:]]|$)' <<<"$seg" \
        && block "this gh command handles tokens, keys, secrets or extensions (owner only)"
      grep -Eq -- '--show-token|^gh[[:space:]]+auth[[:space:]]+status.*[[:space:]]-t([[:space:]]|$)' <<<"$seg" \
        && block "gh would print the token"
      # file arguments gh reads outside the sandbox: --body-file X, -F X, --notes-file X, --input X, --source X, field=@X
      read -r -a w <<<"$seg"
      for ((i = 0; i < ${#w[@]}; i++)); do
        t="${w[$i]}"; f=""
        case "$t" in
          --body-file|--notes-file|--input|--source|-F|--field|-f|--raw-field) f="${w[$((i + 1))]:-}" ;;
          --body-file=*|--notes-file=*|--input=*|--source=*) f="${t#*=}" ;;
        esac
        f="$(unquote "$f")"
        case "$f" in *=@*) f="${f#*=@}" ;; @*) f="${f#@}" ;; *=*) f="" ;; esac
        case "$t" in -f|--raw-field) f="" ;; esac   # raw fields never read files
        [ -z "$f" ] || [ "$f" = "-" ] && continue
        inside "$(unquote "$f")" || block "gh reading a file outside the project ($f)"
      done
      grep -Eq '=@["'"'"']?[~$`/]' <<<"$seg" && block "gh reading a file outside the project"
      ;;
  esac
done < <(sed -E 's/(\&\&|\|\||;|\||\(|\)|`|\$\()/\n/g' <<<"$cmd")
exit 0
