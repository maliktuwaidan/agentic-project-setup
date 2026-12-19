# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<server>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.
An entry marked `Kept` stays here until numbers show it is gone (a `cost` or `hiccup` entry is never dropped without them).

<!-- entries below -->

<!-- from server-28c40e, synced 2026-12-16 -->
- 2026-12-14 | cost | token-usage agents-over-40
  What: 124 of 431 agents ran over 40 calls (agent-token-usage).
  Cost: 81% of agent tokens; 233k per call after call 40 vs 107k before
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: tightened in PR #41 and #61; another server's last 2 days show 0 of 49 agents over 40 calls. Drop when the source server's next weekly report shows it gone.
- 2026-12-14 | cost | token-usage main-context
  What: main session context median 244k per call (agent-token-usage).
  Cost: 3300 of 3608 main calls read over 150k
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
  Kept 2026-12-16: tightened in PR #61 and the context-nudge hook (PR #72); another server's last 2 days: median 179k, 2264 of 3485 over 150k (65%). Not gone.
- 2026-12-14 | cost | token-usage one-tool-calls
  What: 72% of agent calls carried one tool call (agent-token-usage).
  Cost: each extra call re-reads the context
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days: 64%. Not gone.
- 2026-12-14 | cost | token-usage file-reads
  What: 700 whole-file reads over 5 KB and 81 repeat reads (agent-token-usage).
  Cost: each stays in the context and is re-read on every later call
  Rule: split and brief agents as token-cost 2 says; rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days: 31 whole-file reads over 5 KB, 2 repeat reads. Drop when the source server's next weekly report shows a like drop.
- 2026-12-14 | cost | token-usage schema-loads
  What: 31 ToolSearch loads in one session (agent-token-usage).
  Cost: loaded schemas are re-read on every call
  Rule: start fresh or hand the step to one agent (token-cost 1); rule already followed: tighten it.
  Kept 2026-12-16: another server's last 2 days show no schema-load warning. Drop when the source server's next weekly report shows it gone.

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-16 | hiccup | kit CI, openSUSE Leap 15.6 install job
  What: the Leap 15.6 job failed 3 of 5 runs in one day on mirror errors (zypper exit 106 "Failed to retrieve new repository metadata", then the 30-minute job timeout), which turned the `gate` check red on two PRs with no kit change at fault.
  Cost: 3 re-runs, 2 merges held about 1 to 2 h (session transcript).
  Rule: retry `zypper refresh` with a backoff in the Leap install step (or treat exit 106 as a mirror outage) so a distro mirror outage does not block kit merges.
  Kept 2026-12-16, owner decision: the logs show each failing repo hung 3 to 5 min on a curl timeout (Leap: 3 update repos, about 14 min, then the 30-min job limit; Tumbleweed: OSS repo skipped, exit 104), so a retry adds time and does not fix it. Options: prune the unused openSUSE repos in `tests/distro.sh`, or let the openSUSE jobs not fail `gate`. Every run since 07:19 UTC passed. (seen again 2026-12-16: the Leap job timed out on #80, a re-run passed)
  Promoted 2026-12-16 (owner chose pruning): `tests/distro.sh` keeps only repo-oss on openSUSE; every kit package installed from it alone (Leap 15.6: 87 in 27 s, Tumbleweed: 98 in 16 s) (LESSONS-LOG). A Tumbleweed repo-oss outage can still fail the job.
