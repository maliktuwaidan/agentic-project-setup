# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<host>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.

<!-- entries below -->

<!-- from ni-web-01, synced 2026-12-13 -->
- 2026-12-07 | gotcha | ship tail, merge race
  What: a one-call land (wait for CI, then merge) waited 23 to 28 min on CI and was refused 3 times in one session because another session merged to the same repo meanwhile.
  Rule: agree a merge hold on the repo before running the land.
- 2026-12-07 | gotcha | Bash tool, heredoc
  What: a line starting with `;` after a heredoc terminator was a syntax error, so a chained cleanup needed a second call.
  Rule: put the chained command on the heredoc's opening line, or on its own line.
- 2026-12-07 | gotcha | Edit tool, trailing space
  What: a trailing space in new_string was dropped again (3rd time in one session), joining two words in a script's output line; no test covered that line.
  Rule: never end old_string or new_string on a space; end the match on the next word.
- 2026-12-07 | false-positive | agent-token-audit, directory marketplace
  What: plugins from a directory-source marketplace are read in place, but installed_plugins.json records a cache path that does not exist, so the audit warns "install folder not found" and skips them.
  Rule: fall back to the marketplace's own folder (known_marketplaces.json) when the recorded installPath is missing.
- 2026-12-07 | gotcha | tests with a fake runner
  What: a fake systemd-run that runs its command made "ran on the host" and "ran in the sandbox" print the same, so a routing test passed on the unfixed code; the red run seen was against an intermediate version.
  Rule: assert the fake was not called, and see the test fail on the original code, not on a draft.
- 2026-12-07 | gotcha | parallel subagents, worktrees
  What: two subagents shared one scratchpad and overwrote each other's files; a commit in a linked worktree ran the main checkout's hook script, so a newly wired check did not run.
  Rule: give each agent its own scratch subfolder, and run newly added hook checks by hand.
- 2026-12-07 | gotcha | headless screenshots of reference sites
  What: smooth-scroll sites screenshot blank headless, and a wheel-scroll retry hit the timeout.
  Rule: cap time per site, save each shot as it is taken, else report the site as code-checked only.
- 2026-12-07 | gotcha | site mockups on real CSS
  What: a mockup class name collided with a live site class and only showed at one breakpoint.
  Rule: grep the live CSS for each new class name before using it.
- 2026-12-07 | gotcha | ship status right after land
  What: `<site>-ship-local status` still says "main <sha> not shipped yet" after a ship and merge, naming main from before the merge (seen on all three sites, twice today).
  Rule: compare the tree of origin/main with the shipped head before calling anything unshipped.
- 2026-12-07 | gotcha | mockup overflow check
  What: a rect-based overflow check flags a decorative `::before` that overhangs its parent on purpose.
  Rule: exempt that selector with a comment, do not change the design to satisfy the check.
- 2026-12-07 | gotcha | shell after a heredoc
  What: a line starting `; rm` after a heredoc terminator is a bash syntax error.
  Rule: put the next command on its own line without a leading `;`.
- 2026-12-09 | gotcha | Edit tool, line joins
  What: besides a trailing space, an Edit whose new_string ends in whitespace joined the next line, and an Edit that deleted a whole line plus its leading newline joined its neighbours (seen again after the 2026-12-07 trailing-space entry).
  Rule: run `git diff --stat <file>` after any temporary revert or line deletion, and end the match on the next word.
- 2026-12-09 | gotcha | subagent probe files
  What: an unknown agent left a stray untracked probe test in a task worktree that the implementer had not staged.
  Rule: tell every agent given a worktree to write probe files only inside that worktree, and check `git status --short` of the task worktree before integrating.
- 2026-12-09 | gotcha | git stash in worktrees
  What: a bare `git stash` in a linked worktree uses the stash stack shared with every other worktree.
  Rule: use a temporary WIP commit instead, and say so in implementer and reviewer dispatches.
- 2026-12-09 | gotcha | rtk, variables in commands
  What: `VAR=<path>; rtk bypass <cmd> "$VAR"` lost the variable because rtk rewrites the first command, seen by the reviewer and the controller.
  Rule: write paths literally in rtk commands.
- 2026-12-09 | gotcha | rtk, condensed output
  What: rtk reported "No such file" for `wc -l` and `tail` on a path that exists, and condensed `mix test` output to nothing a grep can match.
  Rule: confirm a missing file with `ls` before acting on it, and run the test command under `rtk bypass` before grepping its summary line.
- 2026-12-09 | gotcha | controller, box load before heavy runs
  What: a background "wait until CPU is under the cap" reported a dip between two runs of a running writer, a full suite beside other worktrees' runs failed heavy tests on time, and one load check per gate was not enough.
  Rule: measure load in the foreground right before each heavy run (10 s windows in one command), dispatch in the next call, integrate one branch at a time and start no writer's gate while an integration runs.
- 2026-12-09 | gotcha | bash, root checks
  What: bash takes `EUID` and `UID` from the environment when present, so a root check can be faked, and a script clearing an env knob when `EUID` is 0 ran `dirname` before the clearing line.
  Rule: test root with `/usr/bin/id -u`, and put the clearing line before the script's first command.
- 2026-12-09 | gotcha | Write tool, bidi characters
  What: the Write tool stores a bidi override character as a literal character, which Elixir refuses to compile.
  Rule: build such strings from code points (`<<0x202E::utf8>>`) instead of typing them.
- 2026-12-09 | gotcha | shell, pgrep in wait loops
  What: `pgrep -f <name>` in a wait loop matched its own wrapper shell and never finished.
  Rule: wait on a PID or an output file.
- 2026-12-09 | gotcha | controller, handing over a fix line
  What: a "safe to hand over" verdict depended on which checkout the handed-over line pointed at.
  Rule: run `git merge-base --is-ancestor <fix> HEAD` in that path before saying it is safe.
- 2026-12-10 | gotcha | Terminal tab handover
  What: a handed-over line typed into a Terminal tab while the owner might run the same line made its `tee` truncate the first run's output file.
  Rule: give each run its own output file name, and check for a running or finished install before typing.
- 2026-12-10 | gotcha | controller, ship announcement
  What: a green gate in a task worktree's database is not the main checkout's database.
  Rule: run the main checkout's own gate before announcing a ship.
- 2026-12-10 | gotcha | controller, reply buttons
  What: a reply button that only confirms "done" got clicked without the step being done.
  Rule: measure an owner step the server can observe instead of asking, and word buttons by what the owner sees.
- 2026-12-10 | gotcha | subagent-driven-development, reviewer on a shared checkout
  What: a controller change staged in the checkout appeared during a read-only final review of an earlier head.
  Rule: commit controller edits before dispatching a reviewer on the same checkout, or tell the reviewer what is staged.
- 2026-12-10 | gotcha | subagents, waiting on a background gate
  What: a foreground `tail -f | grep -m1` on a background gate's output was moved to the background and fired a second notification.
  Rule: wait for the gate's own completion notification and arm nothing else.
- 2026-12-10 | gotcha | controller, answers typed into the shell
  What: the owner's answer "Q1 B" arrived as a failed shell command, not as a chat message.
  Rule: act on the plain reading, say so in the reply and offer a one-click correction; record the later chat confirmation verbatim.
- 2026-12-10 | gotcha | subagent-driven-development, cannot-verify items
  What: the controller "confirmed" a reviewer's cannot-verify item by reading a dependency and was wrong.
  Rule: resolve a cannot-verify item with a failing-first test in the fix round, and tell the implementer to stop if the test passes.
