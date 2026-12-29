# Token cost: why

The measured reason for a step of `SKILL.md` (and MAIN-3.2), by step ID. Not needed to follow a step. Every number was measured on a real server.

- **TOK-1.2**: main context 271k per call at the median, 89k fresh; one day's 93 calls would have read 17.3M instead of 24.3M. 2026-12-24: plan and build in one session: 113 of 129 calls over 200k, 35.9M tokens. The 200k reminder waits for a new prompt, so the gate asks at 100k.
- **TOK-1.3**: 14 PRs in one session, about 3.2 ship-step calls each at about 237k context.
- **TOK-1.4**: 106 of 117 calls read 150k+. Three per-repo gates woke a session 12 times for text-only "Waiting." turns, about 4.3M tokens.
- **TOK-1.5**: 2026-12-27, 4 of 5 sessions went over 200k and 2 released above it; an edit was refused at 385k after the owner's go-ahead (146 s).
- **TOK-1.6**: 2026-12-29, 20 of 38 sessions worked on past 200k after the notice, 5 met the 250k edit refusal before their last edit.
- **TOK-1.7**: 2026-12-21, 426 of 954 main calls in 11 sessions were over 250k and read 151M of 243M tokens. Reviews pass: decision 59.
- **TOK-1.8**: 2026-12-20, 9 sessions ran to 240k to 430k before a compaction; one read 46.7M tokens, 185 of 227 main calls over 150k, and took a release and a retro in the build session.
- **TOK-1.9**: 2026-12-20, two answers at 296k started a build round and a release: 52 main calls, 17.9M tokens; 13 of 36 answers in 7 days arrived over 200k (6 sessions), and 0 of 15 typed prompts behind an app status note had got the reminder line.
- **TOK-1.10**: 2026-12-24, two sessions went from 81k to 192k and 243k in 11 or fewer read calls: 18.2M tokens.
- **TOK-1.11**: 30 schema loads were re-read for 9.7M tokens before a compaction dropped them.
- **TOK-2.3**: agents sharing one port, one test database and the same demo logins broke each other's checks and looks; one overwrote a test another had committed.
- **TOK-2.4**: two agents overwrote one scratchpad; a stray probe test reached a task worktree; a staged controller change showed up in a read-only review. 2026-12-27, a worker asked for each edit because its worktree root was not an allowed folder: 1,315 s. 2026-12-29, the rule stood here but no dispatch text named a subfolder: two agents used one file name in the shared scratch folder, and a commit failed without its message file.
- **TOK-2.6**: 2026-12-27, 4 agents in 2 sessions reached the cap before their last step, often the browser look. Agents with 80+ calls took 69% of agent tokens; calls after an agent's 40th read 239k each against 131k before. Tasks sized per page or phase still ran over: 37 of 94 agents passed 40 calls and read 159M of 258M agent tokens. A turn limit counts model turns, not calls.
- **TOK-2.8**: one build agent ran 237 calls up to 622k context. 2026-12-29, three builders of hook changes each reached the 40-call cap with the code committed and 6 to 8 rule or doc lines left: 3 more agent starts of about 41k to 45k tokens, one more parent wake-up each, and two reviews then blocked on the code, after the doc text was written.
- **TOK-2.9**: WORK-1: 5,605 file prints, 1,089 whole-file reads and 522 repeat reads put about 10.5M tokens into agent contexts. WORK-2: 72% of agent calls carried one tool call. WORK-8: 2026-12-20, one agent for 8 files wrote the tests first, ran them at call 40 and stopped on an unread compile error: 2 agents, 78 calls, 3.1M tokens.
- **TOK-2.10**: 67 parent calls (17.7M) woke on an agent's interim notice and did nothing; 7 subagents in one session hit the 180 s cut and two waited with bare `until` loops, which are moved to the background too; 2026-12-17: a quick test mode ran only lint (exit 0), and a wrapper notified "completed" while its test VM still ran.
- **TOK-2.11**: about 70 text-only wakes at 150k to 420k context in 9 sessions, about 12,000 s and 60M tokens. 2026-12-29, 9 agents only polled a background job, about 2.0M tokens; a reviewer started beside its builder waited 2,400 s for a report that never came.
- **TOK-2.12**: the read-only search agent starts at about 23k, the general agent at about 60k. `lean-worker`'s first-call context: measure it on first use and record it as a `cost` lesson.
- **TOK-2.13**: one fix wave of 42 calls cost 10.8M at 258k per call; fresh agents of that length average 158k.
- **TOK-2.14**: a controller "confirmed" one by reading a dependency and was wrong.
- **TOK-2.15**: 44 main calls (14.2M) before one local browser run found the cause.
- **TOK-2.16**, **TOK-2.17**: 2026-12-27, 55 more text-only status turns in 2 sessions, 15.8M tokens; one parent still relayed results after its handover. 2026-12-29, two sessions edited one shared notes file: an edit was refused twice.
- **TOK-2.18**, **TOK-2.19**: 2026-12-27, one guard was blocked four times, and the design changed only after the second: 16.1M of 25.8M tokens came after the first.
- **TOK-2.20**: a 72 KB diff that the reviewer read too stayed in the main context for a whole session.
- **TOK-2.21**: 2026-12-21, the same four fixes went to two sessions 11 minutes apart. 2026-12-29, one open item had two owners three times: 1.5M tokens for a second session started 6 s after the first, about 399k for a second review of the same head after a hand-over, and one extra owner decision.
- **TOK-3.1**: 4 gate runs and 2 revalidate passes for one feature; 2026-12-24, 75 min killed for a late piece. 2026-12-27, gates started beside the review: one doc finding forced a second run of all of them, about 33 min extra (three gates of about 11 min each).
- **TOK-3.2**: 2026-12-17, a release merged on green CI alone, and the review afterwards found 2 defects and forced a second release. `land || gh ...` merges past a land refusal. Land holds a lock per PR.
- **TOK-3.3**: 2026-12-16, two main sessions waited on CI in 14 and 11 chunked 170 s calls, then merged apart: 4,538 s and 14.3M tokens.
- **TOK-3.4**: a background load check missed a running writer; heavy tests failed on time beside other worktrees' runs. 2026-12-26, a suite started at about 800 MB available ran the server out of memory: 895 tests failed for no code reason and a live service lost its database for a moment.
- **TOK-3.6**: preflight plus two release pipelines pushed a 4-core box to load 82, and three repos failed on timeouts.
- **TOK-3.7**: 228 and 127 hand runs in 30 sessions.
- **TOK-4.1**: 116 review agents under 30 calls took 8% of agent tokens; test output is about 1,000 characters per run.
- **TOK-4.2**: 2026-12-16, a guard merged unreviewed had a High bypass that the review after the merge found: 1 extra PR, 3 CI runs, about 2 h live with the hole.
- **TOK-4.3**: a PR that wired a hook into every session merged with 0 reviews.
- **TOK-5.1**: a hand sum gave 39.3M where the real figure was 24.3M (each API call counts once, by message id).
- **MAIN-3.2**: 2026-12-27, 8 holes, most of them gaps in the design, were found only after 5 built and reviewed tasks: one extra session, 28M tokens.
