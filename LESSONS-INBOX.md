# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<server>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.

<!-- entries below -->

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-16 | tool | agent-hiccups E1
  What: E1 "two agents edited one file" fired on agents that ran one after the other (a fix round on the same files, time windows did not overlap); 2 of its 3 hits are false alarms, in 2 sessions.
  Rule: in the kit, E1 counts a file only when the two agents' first-to-last timestamps overlap; add a sequential-agents fixture to tests/hiccups-test.sh.
