# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<host>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.

<!-- entries below -->

<!-- from server-b9f5f3, synced 2026-12-15 -->
# Stack lessons inbox

Stack lessons from this server. Format: /lesson skill. Send with: agent-lessons stack-sync

<!-- entries below -->
- 2026-12-13 | gotcha | read-only prod shell wrapper
  What: the wrapper refused a whole batched read because one `rpm -q` package list named the sudo package, and the refusal hid every other line of output.
  Rule: keep the bare word "sudo" out of commands sent through the read-only prod wrapper, even as a package or grep term; query that package in a separate call or by pattern.
- 2026-12-14 | gotcha | pipefail and grep -q in an assignment
  What: `x=$(cmd | grep -q pat)` under `set -euo pipefail` can exit 141 (grep closes the pipe early) and abort the script.
  Rule: pick or test a line with a command that reads all input (`sed -n 1p`, `git remote get-url origin`), never `grep -q` inside a pipefail pipe.
- 2026-12-14 | cost | copied tree trips the new-file size cap
  What: copying a whole script tree from one repo into another was refused by the target's commit gate: every copied file counts as new, and 16 were over its small new-file cap.
  Rule: before planning to commit a copied tree, measure it against the target gate's caps; a frozen third-party snapshot belongs under a vendor/ path the gate already skips.
- 2026-12-14 | gotcha | settings hooks reload mid-session
  What: hooks added to ~/.claude/settings.json took effect in the running session at once, so the next settings edit through Bash was refused by the guard just wired.
  Rule: write every settings change in one step before wiring a guard that covers it, and prove a new guard live with a harmless probe (a read of a missing file it denies).
- 2026-12-14 | gotcha | path rewrite breaks a test fixture that stubs the old path
  What: rewriting a detection path in shipped scripts (a "does this tool exist here" check) passed every repo's CI, but a separate setup repo's test built a fake HOME with a stub at the OLD path, so it failed only after the release.
  Rule: before releasing a path rewrite, grep every test fixture (fake HOME, stub files) for the old path, not only the code that runs it.
- 2026-12-14 | gotcha | hook engine path captured in a long-lived host process
  What: hooks resolved their engine as ${VAR:-fallback}. The desktop app's backend server (alive for days, survives an app restart) captured VAR at its own start and handed it to every session it spawned; the settings-file env did not override it. Removing the old path VAR named blocked every Bash and Edit call in old AND new sessions.
  Rule: before removing a path an env var names, check `/proc/<pid>/environ` of the host server process, not only the settings file; restart that process first. In the hook, fall back when the env path is missing, not only when the variable is empty.
- 2026-12-14 | gotcha | hook falls back to a local-only link and fails open in a worktree
  What: a guard hook resolved its engine as ${VAR:-$ROOT/.claude/engine}. That link exists only in the main checkout (untracked), so a hook run from a linked worktree with VAR unset sourced nothing and let every command through.
  Rule: a guard's fallback path must be tracked in the repo (or the guard must deny when its engine is missing); test the guard once from a fresh worktree with the variable unset.
- 2026-12-15 | gotcha | a .semgrepignore replaces opengrep's built-in ignores
  What: adding a .semgrepignore for two known findings made opengrep scan test/ and vendor/ too (files scanned 273 -> 332) and raised new findings.
  Rule: every .semgrepignore the kit writes or suggests starts with opengrep's default list (.git/, node_modules/, build/, dist/, vendor/, *.min.js, test/, tests/, ...) plus ':include .gitignore'; compare the "Ran N rules on M files" count before and after.
- 2026-12-15 | decision | decision 39 on Forgejo: job token reads the runs API
  What: security-gate.sh is GitHub-only (gh run list). On Forgejo 17 the job token (forgejo.token) can read GET /api/v1/repos/<o>/<r>/actions/runs from a production runner; runs carry workflow_id (file name), status, prettyref and created with a +07:00 offset, which jq's fromdateiso8601 rejects.
  Rule: the manual CI step for forgejo can ship a curl+jq gate on that endpoint (parse created with GNU date, not jq), proved by a one-commit probe workflow on a branch.
- 2026-12-15 | cost | a multi-repo release overloads a small CI box
  What: a release script merged repo A, then B, then ran repo C's local test suite as a preflight, while A's and B's release pipelines ran their suites on the same 4-core, 7.5 GB box. Load reached 82: C's preflight hit 3 test timeouts (1071 s run), B's compile timed out, A's test failed; no app was at fault.
  Rule: on a box that runs CI suites, run every repo's local preflight before the first default-branch push of a multi-repo release (or wait for the pushed pipelines' test jobs); after a red release, measure load (vmstat 5 3) before re-running.
- 2026-12-15 | tool | Forgejo: a failed run can stay "blocked" and hold the concurrency group
  What: a workflow with `concurrency` and `cancel-in-progress: false` on the default branch had a run whose test job failed while its later jobs stayed "created"; the run's status stayed "blocked", and the next dispatched run sat "waiting" for 2 hours with idle runners and no log line.
  Rule: a run "waiting"/"pending" with idle runners: list runs (`GET .../actions/runs`) and look for an older "blocked" run in the same group; cancel it (`POST .../actions/runs/<id>/cancel`, 204) and the new run starts.
