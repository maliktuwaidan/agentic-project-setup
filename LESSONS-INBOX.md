# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<server>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.

<!-- entries below -->

<!-- from server-b9f5f3, synced 2026-12-16 -->
- 2026-12-15 | gotcha | agent-lessons stack-sync
  What: stack-sync printed two "awk: warning: escape sequence `\|' treated as plain `|'" lines on a successful sync, and left the inbox file empty, header included.
  Rule: in the kit, write the awk pattern without the `\|` escape (gawk takes `|` plain) and keep the inbox header when emptying it; a sync must print no warnings.
  Fixed: kit PR #56 (ENTRY_RE uses `[|]`; route test pins it), merged 2026-12-15 (c860e6d) and installed here.
- 2026-12-15 | gotcha | agent-lessons stack-sync
  What: stack-sync puts `uname -n` (short form) into the branch name, the commit message and a `<!-- from HOST -->` comment, and the branch is pushed to the public kit repo. A server hostname can carry a project or customer name, which the inbox rule keeps out of the public repo.
  Rule: in the kit, take the label from a configured neutral server alias (default a short hash of the hostname), never the raw hostname.
  Fixed: kit PR #56 (AGENT_STACK_SERVER, default server-<hash>), merged 2026-12-15 (c860e6d) and installed here.
- 2026-12-15 | hiccup | B4 session-start advisory
  What: a session proved a session-start "setup check FAIL" advisory stale by running the failing sub-check alone (175 s, it passed), but only the full validation run writes the status file the advisory reads, so the next session got the same stale advisory.
  Cost: 175 s, 0 extra tokens, 2 sessions (agent-hiccups A8)
  Rule: when a sub-check proves a status advisory stale, rerun the full validation that writes the status, so the advisory clears; better, the advisory text names that command as the way to clear it.
  Fixed: on this server 2026-12-15, the advisory text now says this, and a selftest pins it (PR open, not merged).
