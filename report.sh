#!/usr/bin/env bash
# agent-stack-report: send failure reports to the kit repo (bootstrap links it as ~/.local/bin/agent-stack-report).
#
#   agent-stack-report status    on or off, target repo, waiting reports, gh login
#   agent-stack-report show      print waiting reports as they would be sent
#   agent-stack-report send      send waiting reports: one GitHub issue per fingerprint (step + distro + kit commit),
#                                a repeat adds a comment to the open issue. Needs gh logged in; else the report waits.
#   agent-stack-report on|off    automatic reports on or off (kept until changed; same as install.sh --report/--no-report)
#
# install.sh and bootstrap.sh save a summary when a run fails (report_save in install.sh): step, exit code,
# message, distro, CPU, kit commit, tool versions. No logs. Home path, user, host and token-like values are removed.
# Both run 'send' at the end of every run, so a report saved before gh login goes out on the next run.
# Env: AGENT_STACK_REPORT=0|1 (this run only), AGENT_STACK_REPORT_REPO (default the kit repo).
set -uo pipefail

HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# report_on, report_choice, REPORT_DIR, log, have
# shellcheck source=install.sh
AGENT_STACK_LIB=1 . "$HERE/install.sh"
set +e
REPO="${AGENT_STACK_REPORT_REPO:-maliktuwaidan/agentic-project-setup}"

warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
to() { if have timeout; then timeout 60 "$@"; else "$@"; fi; }
field() { sed -n "s/^$1=//p" "$2" | head -n 1 | tr '`|' "'/"; }
waiting() { compgen -G "$REPORT_DIR/*.report" || true; }
gh_ready() { have gh && to gh auth status -h github.com >/dev/null 2>&1; }

sudo_no_terminal() { # sudo_no_terminal <report file>: the run failed because sudo could not ask for a password
  case "$(field msg "$1")" in
    *"a terminal is required"*) return 0 ;;
    # the summary holds the command name only, so ask sudo now: 'send' runs right after the failure
    # shortcut: a host that allows only some commands without a password looks the same, save sudo's own message when that matters
    "command failed: sudo") have sudo && ! (: </dev/tty) 2>/dev/null && ! sudo -n true 2>/dev/null ;;
    *) return 1 ;;
  esac
}

title() { echo "install failure: $(field step "$1") on $(field os "$1") (kit $(field kit "$1" | cut -d' ' -f1))"; }

body() { # body <report file> <first line>
  local f="$1"
  printf '%s Summary only, no logs.\n\n' "$2"
  printf -- '- Step: `%s` (exit %s)\n' "$(field step "$f")" "$(field rc "$f")"
  printf -- '- Message: `%s`\n' "$(field msg "$f")"
  printf -- '- Where: `%s`\n' "$(field where "$f")"
  printf -- '- Kit: `%s`\n' "$(field kit "$f")"
  printf -- '- OS: `%s`, CPU: `%s`, package manager: `%s`, container: %s\n' \
    "$(field os "$f")" "$(field cpu "$f")" "$(field pkg "$f")" "$(field container "$f")"
  printf -- '- Run: %s, flags: `%s`\n' "$(field run "$f")" "$(field flags "$f" | grep . || echo none)"
  printf -- '- Versions: %s\n' "$(field versions "$f" | sed 's/^ *//')"
  printf -- '- Seen: %s time(s), last %s\n\n' "$(field seen "$f")" "$(field time "$f")"
  printf 'fingerprint: `%s`\n\n' "$(field fp "$f")"
  printf '<sub>Sent by agent-stack-report. Turn off on a server: `~/agent-stack/install.sh --no-report`.</sub>\n'
}

find_issue() { # find_issue <fingerprint>: number of the open issue with this fingerprint; fails when GitHub is not reachable
  local out
  out="$(to gh api -X GET "repos/$REPO/issues" -f state=open -f per_page=100 --paginate \
    --jq '.[] | select(.pull_request == null) | select((.body // "") | contains("fingerprint: `'"$1"'`")) | .number')" || return 1
  printf '%s\n' "$out" | head -n 1
}

do_send() {
  local f fp n url files=()
  report_on || return 0
  while IFS= read -r f; do
    if [ -n "$f" ] && sudo_no_terminal "$f"; then
      warn "$(field step "$f") failed on sudo and there is no terminal: sudo may need a password, no issue sent, report kept: $f. Run in your own terminal: $HERE/install.sh --install-prereqs"
    elif [ -n "$f" ]; then
      files+=("$f")
    fi
  done < <(waiting)
  [ "${#files[@]}" -gt 0 ] || return 0
  if ! gh_ready; then
    log "failure report waiting in $REPORT_DIR: it is sent when gh is logged in (gh auth login, then agent-stack-report send)"
    return 0
  fi
  for f in "${files[@]}"; do
    fp="$(field fp "$f")"
    [[ "$fp" =~ ^[0-9]+$ ]] || { warn "bad report file, skipped: $f"; continue; }
    if ! n="$(find_issue "$fp")"; then warn "cannot reach GitHub: report kept, sent on the next run"; return 0; fi
    if [ -n "$n" ]; then
      to gh issue comment "$n" -R "$REPO" --body "$(body "$f" 'Same failure again.')" >/dev/null \
        || { warn "comment on issue #$n failed: report kept"; continue; }
      url="https://github.com/$REPO/issues/$n"
    else
      url="$(to gh issue create -R "$REPO" --title "$(title "$f")" --body "$(body "$f" 'Automatic install failure report from agent-stack.')")" \
        || { warn "issue create failed: report kept"; continue; }
    fi
    rm -f "$f"
    log "failure reported: $url"
  done
  return 0
}

do_show() {
  local f files=()
  mapfile -t files < <(waiting)
  [ "${#files[@]}" -gt 0 ] || { echo "no waiting reports"; return 0; }
  for f in "${files[@]}"; do printf '== %s\n%s\n\n' "$(title "$f")" "$(body "$f" 'Automatic install failure report from agent-stack.')"; done
}

do_status() {
  if report_on; then echo "failure reports: on (to $REPO)"; else echo "failure reports: off"; fi
  echo "waiting: $(waiting | grep -c . || true) ($REPORT_DIR)"
  if gh_ready; then echo "gh: logged in"; else echo "gh: not logged in (reports wait)"; fi
}

case "${1:-status}" in
  status) do_status ;;
  show) do_show ;;
  send) do_send ;;
  on) report_choice --report ;;
  off) report_choice --no-report ;;
  *) echo "agent-stack-report: unknown command: $1 (status, show, send, on, off)" >&2; exit 1 ;;
esac
