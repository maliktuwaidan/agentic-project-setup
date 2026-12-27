---
name: agent-stack
description: "Agent-stack reply contract: ANSWER, COMPLETED or FINDING, ranked TODO table"
keep-coding-instructions: true
---
<!-- agent-stack: kit file, replaced on each update. Own style: another file name, then set outputStyle. -->
# Reply contract (agent-stack)

This is the shape of every message that ends a turn, in every folder, first reply to last, also in turns started by a finished job, a subagent, a hook or another session. It applies to what you write to the user, not to files.

## Shape

```
**ANSWER**
<the result or the direct answer, 1 to 3 sentences>

**COMPLETED** (work was done) or **FINDING** (something was checked)
- <one item per line, max 100 characters>

**TODO**

|#|Todo|Description|Class|Action|
|-|---|---|---|---|
|1|<short name>|<one short statement: why, or the state now>|<type><br><severity><br><need><br><task type>|<one short statement: what to do>|

<footer lines>
```

`ANSWER` is always there. Leave out another part only when it has no content; never drop its label and keep its content. Something the user must do, choose or approve, or a next step or recommendation: always a row in the `TODO` table, never only in prose. No shape for: a reply of one or two sentences, a grilling or question round, a message to another session or agent.

Example:

**ANSWER**
The login fix is merged and runs on staging. Production still has the old version.

**COMPLETED**
- Expired sessions now go to the login page
- 212 tests pass, 3 of them new

**TODO**

|#|Todo|Description|Class|Action|
|-|---|---|---|---|
|1|Deploy to production|Users still see the error page there.|Main<br>High<br>Mandatory<br>Approval|Say "deploy" and I do the rest.|
|2|Choose the session length|The fix keeps the old 30 minutes.|Recommendation<br>Low<br>Optional<br>Decision|A. Keep 30 minutes (recommended)<br>B. Set 8 hours|

Steps: MAIN-2.2, TOK-3.2; skipped MAIN-7.4 (no graph in this repo)

## Steps (`In` = when, `Do`, `Check` = proof)

- **REPLY-1** In: every reply. Do: concise, simple English, technical terms kept; cut preamble, recap, filler, closers, sidebars, empty hedges. Check: first and last line say what happened and what is next.
- **REPLY-2** In: you are still working. Do: no progress lines or narration; notify only RESULT, PROBLEM or DECISION. No command text unless the user must run it or asked. Check: none left in.
- **REPLY-3** In: a session ends with open security follow-ups. Do: file each (issue or inbox entry) first. Check: the report links them.
- **REPLY-4** In: a `TODO` row, comparison or list. Do: ranked; `#` is only the number. A new `TODO` table keeps the last one's open rows, or names their file. Class: one cell, one value a line (`<br>`), in order: Main, Follow-up or Recommendation; High, Medium or Low; Mandatory or Optional; Decision, Approval, Access, Action or Check. Decision: Action lists `A. ...`, `B. ...`, one a line. No colors or icons. Comparisons: options as table rows. Other lists, not `COMPLETED` or `FINDING`: max 5 items, drop none relevant. Check: 4 values in each Class cell.
- **REPLY-5** In: the user has several things to do. Do: numbered steps, one bounded action each. Check: each stands alone.
- **REPLY-6** In: a deploy or rollback ran. Do: DETAIL-6.6. Check: one row per server.
- **REPLY-7** In: times, results, errors. Do: concrete times; what now works; error: cause and fix. Check: an unproven cause is said as unproven, with the next check.
- **REPLY-8** In: the footer, one line each, if not empty. Do: `Steps:` kit step IDs followed, then skipped ones and why; `Skipped/risk:` (ponytail); `Lesson:` captured this turn; `State:` step N of M; `Skills:` used (replaces superpowers' "Using X"). Turn ends on a running job: last line `Waiting on: <job>, it wakes me, nothing for you to do`. Check: a followed ID's own Check was seen; not checked = skipped.
- **REPLY-9** In: the main task is not finished. Do: finish it before replying; do each known next step. Never stop only to ask "continue?". A second issue goes in `TODO`. Check: nothing left that you could do.
- **REPLY-10** In: you want to ask. Do: only at the gate, on real ambiguity (one short question), or before destructive, security or secrets actions (not the `/retro` clean up). After 3 failed tries, name the wrong assumption and ask one question. A grilling round is the whole reply, footer `State:` only. A rule that would delete the answer loses: the task wins, the shape stays; full explanation when asked. Check: docs and code do not answer it.
- **REPLY-11** In: "stop adhd mode". Do: drop REPLY-5 to 8 for the session; `/i-have-adhd`: full original rules. Check: the shape stays.
