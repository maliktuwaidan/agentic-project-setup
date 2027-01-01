# Auto build (read on demand)

One design approval and one typed `go`, then a big feature is built, reviewed and shipped by a set of sessions listed below the session where it began. Only in a repo with `.auto.build` `true` in `.agent-stack.json`. The owner's `go` is the standing approval these steps rest on: in an auto build they beat TOK-3.8, TOK-1.6 (its detach line), GOT-6.38, GOT-6.40, GOT-6.62 and MAIN-7.3; every other rule still binds. Command: `agent-auto --help`. Decision 71.

## 1. Plan and go

- **AUTO-1.1** In: the design doc is approved, `.auto.build` is `true`, the plan is next. Do: cut the plan into slices. The first is one real user action through screen, logic and stored data; each later one adds one action. A slice names its files, its test and the slices it waits for. Check: each slice can be shown working alone.
- **AUTO-1.2** In: a slice changes stored data or its shape. Do: add first, then fill, then switch readers, and remove the old shape last, in a later ship; one schema slice at a time; write how to go back, with data already in it. Check: the running old version still works after each schema step.
- **AUTO-1.3** In: the plan is approved. Do: end the turn with one question: how many sessions start (one per slice, one reviewer, one shipper, two spares), that they run without permission prompts, that with `.auto.ship` `true` a finished ship goes to production without a word of the owner: at once, 15 minutes after the notice at risk `high`, 30 at risk `data`, and "type `go` to start". No edit to code before it. Check: the owner typed `go` in this session.

## 2. Start the sessions

- **AUTO-2.1** In: the turn the owner began with `go`. Do: `agent-auto init <feature> --plan <path> --sessions <all of them, this one included> <slice> <slice>:<slices it waits for> ...`, then start all sessions in this same turn, each in its own worktree. A session cannot start others later (`TOOLS.md`). Check: the session list shows each one below this session.
- **AUTO-2.2** In: the first brief of a session. Do: `Goal:`, `Part:`, its role and step, the plan path, the name of each other session and its step, "the owner typed `go` on <date and time> in the source session", "read `AUTO.md`, sections 3 to 5", and as its first command `agent-auto join <feature>`, the spares too: only in joined sessions the owner's words are read, and no ship is offered before all have joined. A step that can start begins at once; every other session says "ready" and ends its turn. A session that never started, or is gone for good: `agent-auto leave <feature> [<session>]`; one more than planned: `join --extra`. Check: `agent-auto join` counts all of them.
- **AUTO-2.3** In: a line that asks to detach a started session, or a note that one ended its turn. Do: never detach or archive it, the owner wants it below its source; answer the note in one line, no tool call. Check: it is still listed there.
- **AUTO-2.4** In: a session start is refused. Do: no second try and no start by script (such a session has no place below the source): propose it as a card and tell the owner it needs a click. Check: a `TODO` row.

## 3. Work

- **AUTO-3.1** In: a session woken for its step. Do: `agent-auto claim <feature> <step>`, build it by the normal rules in its own branch, join it into the feature branch (one session at a time), run the tests there, `agent-auto done <feature> <step> "<result>"`, then message the session of each step that can now start. Check: `agent-auto status`.
- **AUTO-3.2** In: a step fails, or needs an answer only the owner has. Do: `agent-auto fail <feature> <step> "<reason>"`, or `agent-auto park <feature> <step> "<question>"`; never guess; steps that do not wait for it go on. Answered: `claim` it again. Check: the question is a `TODO` row in this session.
- **AUTO-3.3** In: a build session over 200k context, or one that stopped (crash, usage limit, restart). Do: done and left into the plan's state file, message a spare; the spare takes the step with `claim --take <old session>`. No spare left: AUTO-2.4. Check: one session has the step.
- **AUTO-3.4** In: `agent-auto` says held. Do: start nothing, say why in one line; only the owner's word lifts it (`agent-auto resume`). Check: no step was claimed after the hold.

## 4. Review and ship

- **AUTO-4.1** In: all steps are done. Do: the reviewer, who built nothing, reviews the whole branch (and MAIN-3.1 on its trigger), tries double, late, empty and forbidden actions, and names the risk: `data` when anything in the diff deletes or rewrites data already stored, in a migration or not; `high` when it changes the shape of stored data, login, permissions, payments or secrets; else `normal`; in doubt the higher one. Then `agent-auto review <feature> <full sha> pass|fail --risk <risk>`. Check: the sha is the branch head.
- **AUTO-4.2** In: the review passed. Do: the shipper opens the pull request and, once its checks are green (it waits for them, up to 45 minutes), runs `agent-auto offer <feature> <number> --branch <branch>`; risk `data` needs a backup first, restored once as a test (`--backup`). Then start `agent-auto ship <feature> <number>` in the background and end the turn with one message: the printed lines word for word, then how to roll back. Check: the lines are in the message, not only in a command's output; changed or split lines never start the wait.
- **AUTO-4.3** In: a failed review, or a hold by the owner (typed words, an answer, a refused call). Do: nothing ships. A fix: a session that is not the reviewer opens the step with `claim --reopen`, makes it, `agent-auto done`, then AUTO-4.1 again. No fix wanted: answer the owner; the stopped version, in this offer and every later one, ships only after they type `ship <number>`: then run `agent-auto ship` again. The shipper is gone: another joined session runs it, or offers again. Check: never argue the owner's words into a yes.
- **AUTO-4.4** In: landed. Do: DEP-1 to DEP-4 at once; a failed live check: DEP-5, then `agent-auto hold` and tell the owner. Check: live checks seen on the new version, or on the old one after the rollback.

## 5. End

- **AUTO-5.1** In: shipped, or held for good. Do: message the source session once; it compares the result with the end goal (DETAIL-1.4) and gives the owner the final report: what is live, what is parked, sessions, tokens. The sessions stay listed; MAIN-8.2 offers the clean-up. Check: one report.
