# Clean up (`/retro`, lesson skill part 4)

Runs by itself, in two moments. Part 1 (sessions): right after the inbox entries are written and the sessions are marked audited (HIC-6.1, HIC-6.2), whether or not proposals are answered, applied or landed. Parts 2 to 4: last, once the approved rows are applied and landed. Why: 2026-12-25, a session delete listed behind a PR waited 8.5 h and took 2 owner requests.

The owner chose this (decision 46): do not ask before deleting a finished session, removing a dead branch or merging a green leftover. The script refuses what is not safe; never get around a `KEEP` by hand (`rm`, `git branch -D`, `--force`).

## 1. Sessions

```
agent-clean sessions
agent-clean sessions <id>... --yes
```

- **CLEAN-1.1** In: the sessions are marked audited. Do: run the first call: it lists audited sessions of every repo and the branches they used (`--project .` when the owner asked for this repo only). Archived sessions, headless runs and app sessions with no match in a fresh session list are `KEEP`; the list is valid 1 hour (HIC-1.1). Check: the list is printed.
- **CLEAN-1.2** In: a session whose last `TODO` section is not clearly empty (`KEEP`, rows printed). Do: write each row that is still true to a lasting file, with the session id or its first 8 characters beside it: the project's open-items note or memory, `docs/lessons/inbox.md` for a lesson, never `/tmp` or a scratchpad. No row is still true: note that there too, with the id. Then `agent-clean sessions <id>... --open-saved <file> --yes`. Check: the id is in the file, else the session stays `KEEP`. Why: 2026-12-24, seven sessions were deleted and their open rows were lost.
- **CLEAN-1.3** In: a session is only waiting for its audit (`not audited`, `changed after its audit`). Do: audit it now (`hiccups.md`), then delete it. Check: `agent-clean sessions` lists it as deletable.
- **CLEAN-1.4** In: sessions whose task is complete: the request is done or the owner dropped it, no open question, no unfinished todo. Do: name only those in the second call, by the full id or a start of it (4 characters or more) that no other session has; `KEEP` with `ambiguous`, `too short`, `cannot read` or `unknown id`: nothing is deleted for that name, give the full id. Not sure: leave it out and say so. A merge-ready branch does not hold a session back: part 2 lands it. The running session stays for the next `/retro`. Check: each is reported deleted. Deleting is permanent: transcript, subagent transcripts, file history; the branch list is saved first; audit results stay in `agent-hiccups`; token reports lose that session; the history of your typed prompts is not touched.
- **CLEAN-1.5** In: an unclear "clean it up" from the owner. Do: it covers only what you recommended, never a permanent delete you advised against: ask. Check: the answer names it.
- **CLEAN-1.6** In: a session the app still holds (`still open`). Do, in this order: (a) list all sessions again, archived ones too, no filter, a high limit, then `agent-hiccups listed`, no file needed (HIC-1.1); (b) delete it with the app's delete tool; (c) within the hour, with no new list in between, `agent-clean sessions <id> --yes`. Check: (c) says deleted; a list made after (b) no longer holds the session, and the answer is `KEEP`. Why: 17 transcripts stayed on disk that way.
- **CLEAN-1.7** In: the app said deleted, and CLEAN-1.6 (c) ran. Do: list all sessions again. One is still there, also when it opens with its old messages: delete it in the app once more and list again; it stays: archive it there with the session tool when it is loaded, else one `TODO` line. Check: a list made after the last delete does not hold it, or it is in `TODO`. Why: 2026-12-29, seven sessions were reported deleted and nobody listed again; the next day the app still showed them, though their transcripts were gone.
- **CLEAN-1.8** In: orphans (the app record is gone, the transcript stays). Do: `agent-clean sessions --orphans [--days N] [--yes]` (N = 14; keep it at 14 or more). It needs a list from the last hour (HIC-1.1: archived ones too, no filter, a high limit, then `agent-hiccups listed`) that reaches back past N days, from the connection that made those sessions (a list shows only its own), else it refuses: list again with a higher limit. A session older than every listed one stays: the app may have cut the list. So does one with no title when a listed session works in its folder, a parent or a child of it. Check: branch names are saved before each delete.

## 2. Branches

```
agent-clean branches
agent-clean branches --yes
```

- **CLEAN-2.1** In: the approved rows are landed. Do: run the first call. The list holds, per repo, the branches of the deleted sessions and of this session, and `lessons/*` of the kit clone (part 3). With a name or `--drop`, add `--repo <path>` for another repo than this one. `MERGED` (merge, squash or rebase) is removed by the second call: worktree, local and remote. Check: the second call names each.
- **CLEAN-2.2** In: each `LEFTOVER`, one at a time, in its own repo. Do: read its log and diff against the default branch, then the row below. Merge only on green checks. Red checks, a conflict you cannot settle from the code, or a refused delete or merge: keep it, one `TODO` line. Merge policy `ask` or `none`: open the PR, the owner merges. An open PR that has the branch as its base: retarget that PR first, or it closes. Check: merged PR number, dropped, or a `TODO` row.

| Leftover | Do |
|---|---|
| Finished work, or this retro's own changes | Land it: merge the default branch in (no rebase), push, `agent-forge pr create`, `agent-forge pr land N`. No `agent-forge` here: `gh pr create`, then `gh pr checks N --watch --fail-fast && gh pr merge N --squash`. A security trigger (MAIN-3.1) still gets its review first |
| Replaced, or its idea was dropped | `agent-clean branches --drop <name> --yes`. The commits stay under `refs/agent-stack/dropped/` in this clone |
| Half done, someone else's work, or you cannot tell | Keep it, one `TODO` line |

- **CLEAN-2.3** In: all leftovers handled. Do: `agent-clean branches --yes` once more. Check: what landed is removed.

## 3. Kit clone

- **CLEAN-3.1** In: a leftover `lessons/*` branch in the clone named in `kit-path` in the kit folder. Do: check again that no entry names a project, host or person (public repo) and that `git log --format='%ae %ce'` of the branch shows only the kit clone's public identity, then land it like CLEAN-2.2 with `gh`, in a temporary worktree so the clone stays on `main`. Conflict in `LESSONS-INBOX.md`: keep both sides. No push access: one `TODO` line. Other kit branches are not part of this step. Check: merged, or in `TODO`.

## 4. Report

- **CLEAN-4.1** In: parts 1 to 3 are done. Do: one table: Item (session or branch), Result (deleted, removed, landed as PR N, dropped, kept), Why. Check: kept items are also in `TODO`.
