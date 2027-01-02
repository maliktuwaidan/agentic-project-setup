# Auto build (read on demand)

One design approval and one typed `go`, then a big feature is built, reviewed and shipped by sessions listed below the one where it began. Only in repo with `.auto.build` `true` in `.agent-stack.json`. Owner's `go` is the standing approval these steps rest on: in an auto build they beat TOK-3.8, TOK-1.6 (its detach line), GOT-6.38, GOT-6.40, GOT-6.62 and MAIN-7.3; every other rule still binds. Command: `agent-auto --help`. Decision 71.

## 1. Plan and go

- **AUTO-1.1** In: design doc is approved, `.auto.build` is `true`, plan is next. Do: cut plan into slices. First: one real user action through screen, logic and stored data; each later one adds one action. A slice names its files, its test, slices it waits for. Check: each slice can be shown working alone.
- **AUTO-1.2** In: a slice changes stored data or its shape. Do: add first, then fill, then switch readers; remove old shape last, in a later ship; one schema slice at a time; write how to go back, with data already in it. Check: running old version still works after each schema step.
- **AUTO-1.3** In: plan is approved. Do: end turn with one question: how many sessions start (one per slice, one reviewer, one shipper, two spares), that they run without permission prompts, that with `.auto.ship` `true` a finished ship goes to production without a word of owner: at once, 15 minutes after notice at risk `high`, 30 at risk `data`, and "type `go` to start". No edit to code before it. Check: owner typed `go` in this session.

## 2. Start the sessions

- **AUTO-2.1** In: the turn owner began with `go`. Do: `agent-auto init <feature> --plan <path> --sessions <all of them, this one included> <slice> <slice>:<slices it waits for> ...`, then start all sessions in same turn, each in own worktree. A session cannot start others later (`TOOLS.md`). Check: session list shows each below this session.
- **AUTO-2.2** In: the first brief of a session. Do: `Goal:`, `Part:`, its role and step, plan path, name of each other session and its step, "the owner typed `go` on <date and time> in the source session", "read `AUTO.md`, sections 3 to 5", and as first command `agent-auto join <feature>`, spares too: only in joined sessions owner's words are read, no ship is offered before all have joined. Step that can start begins at once; every other session says "ready", ends its turn. Session that never started, or is gone for good: `agent-auto leave <feature> [<session>]`; one more than planned: `join --extra`. Check: `agent-auto join` counts all.
- **AUTO-2.3** In: a line that asks to detach a started session, or a note that one ended its turn. Do: never detach or archive it, owner wants it below its source; answer note in one line, no tool call. Check: still listed there.
- **AUTO-2.4** In: a session start is refused. Do: no second try, no start by script (such a session has no place below source): propose it as card, tell owner it needs a click. Check: a `TODO` row.

## 3. Work

- **AUTO-3.1** In: a session woken for its step. Do: `agent-auto claim <feature> <step>`, build by normal rules in own branch, join it into feature branch (one session at a time), run tests there, `agent-auto done <feature> <step> "<result>"`, then message session of each step that can now start. Check: `agent-auto status`.
- **AUTO-3.2** In: a step fails, or needs answer only owner has. Do: `agent-auto fail <feature> <step> "<reason>"`, or `agent-auto park <feature> <step> "<question>"`; never guess; steps that do not wait for it go on. Answered: `claim` it again. Check: the question is a `TODO` row in this session.
- **AUTO-3.3** In: a build session over 300k context, or one that stopped (crash, usage limit, restart). Do: done and left into plan's state file, message a spare; spare takes step with `claim --take <old session>`. No spare left: AUTO-2.4. Check: one session has step.
- **AUTO-3.4** In: `agent-auto` says held. Do: start nothing, say why in one line; only owner's word lifts it (`agent-auto resume`). Check: no step was claimed after hold.

## 4. Review and ship

- **AUTO-4.1** In: all steps are done. Do: reviewer, who built nothing, reviews whole branch (and MAIN-3.1 on its trigger), tries double, late, empty and forbidden actions, names risk: `data` when anything in diff deletes or rewrites data already stored, in a migration or not; `high` when it changes shape of stored data, login, permissions, payments or secrets; else `normal`; in doubt the higher one. Then `agent-auto review <feature> <full sha> pass|fail --risk <risk>`. Check: sha is branch head.
- **AUTO-4.2** In: review passed. Do: shipper opens pull request and, once checks are green (waits up to 45 minutes), runs `agent-auto offer <feature> <number> --branch <branch>`; risk `data` needs a backup first, restored once as test (`--backup`). Then start `agent-auto ship <feature> <number>` in background, end turn with one message: printed lines word for word, then how to roll back. Check: lines are in message, not only in a command's output; changed or split lines never start the wait.
- **AUTO-4.3** In: a failed review, or a hold by owner (typed words, an answer, a refused call). Do: nothing ships. A fix: session that is not reviewer opens step with `claim --reopen`, makes it, `agent-auto done`, then AUTO-4.1 again. No fix wanted: answer owner; stopped version, in this offer and every later one, ships only after they type `ship <number>`: then run `agent-auto ship` again. Shipper is gone: another joined session runs it, or offers again. Check: never argue owner's words into a yes.
- **AUTO-4.4** In: landed. Do: DEP-1 to DEP-4 at once; a failed live check: DEP-5, then `agent-auto hold` and tell owner. Check: live checks seen on new version, or on old one after rollback.

## 5. End

- **AUTO-5.1** In: shipped, or held for good. Do: message source session once; it compares result with end goal (DETAIL-1.4), gives owner final report: what is live, what is parked, sessions, tokens. Sessions stay listed; MAIN-8.2 offers clean-up. Check: one report.
