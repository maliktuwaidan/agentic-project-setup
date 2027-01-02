
## In Claude Code (added at install from `tools/claude-code/lean-worker.md`)

- **WORK-20** In: WORK-1, WORK-4. Do: Read with `offset` and `limit`; Edit and Write for changes. Write refuses an existing file that was seen only through Bash. Check: no "file has not been read" error.
- **WORK-21** In: error "classifier gave no verdict" (auto mode: a hook changed another call in same message, or output filter rewrote a `cat`). Do: resend each refused call alone, one per message, then go on; never stop task on it. Check: each resent call ran.
- **WORK-22** In: WORK-13. Do: hand-back call is `SubagentHandback`: end your run on it with whole report, when you have that tool. Check: it is your last call.
- **WORK-23** In: a waiting call of WORK-3. Do: set `timeout` of `Bash` tool to 180000. Check: call ends in foreground. Why: default of 120 s moves call to background before its 170 s are over.
