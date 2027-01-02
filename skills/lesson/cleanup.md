# Clean up (`/retro`, lesson skill part 4)

Runs by itself, in two moments. Part 1 (sessions): right after inbox entries are written and sessions marked audited (HIC-6.1, HIC-6.2), whether or not proposals are answered, applied or landed. Parts 2 to 4: last, once approved rows are landed. Why: 2026-12-25, session delete listed behind PR waited 8.5 h, took 2 owner requests.

Owner's choice (decision 46): do not ask before deleting finished session, removing dead branch or merging green leftover. Script refuses what is not safe; never get around a `KEEP` by hand (`rm`, `git branch -D`, `--force`).

## 1. Sessions

```
agent-clean sessions
agent-clean sessions <id>... --yes
```

- **CLEAN-1.1** In: sessions are marked audited. Do: run first call: lists audited sessions of every repo and their branches (`--project .` when owner asked for this repo only). Archived sessions, headless runs, app sessions with no match in fresh session list are `KEEP`; list is valid 1 hour (HIC-1.1). Check: list is printed.
- **CLEAN-1.2** In: a session whose last `TODO` section is not clearly empty (`KEEP`, rows printed). Do: write each still true row to lasting file, with session id or its first 8 characters: project's open-items note or memory, `docs/lessons/inbox.md` for lesson, never `/tmp` or scratchpad. None still true: note that there too, with id. Then `agent-clean sessions <id>... --open-saved <file> --yes`. Check: id is in file, else session stays `KEEP`. Why: 2026-12-24, seven sessions were deleted, their open rows lost.
- **CLEAN-1.3** In: a session is only waiting for its audit (`not audited`, `changed after its audit`). Do: audit it now (`hiccups.md`), then delete it. Check: `agent-clean sessions` lists it as deletable.
- **CLEAN-1.4** In: sessions whose task is complete: request done or dropped by owner, no open question, no unfinished todo. Do: name only those in second call, by full id or unique start of it (4 characters or more); `KEEP` with `ambiguous`, `too short`, `cannot read` or `unknown id`: nothing deleted for that name, give full id. Not sure: leave it out, say so. Merge-ready branch does not hold session back: part 2 lands it. Running session stays for next `/retro`. Check: each is reported deleted. Permanent: transcript, subagent transcripts, file history. Branch list is saved first; audit results stay in `agent-hiccups`; token reports lose that session; history of your typed prompts is not touched.
- **CLEAN-1.5** In: an unclear "clean it up" from owner. Do: covers only what you recommended, never a permanent delete you advised against: ask. Check: answer names it.
- **CLEAN-1.6** In: a session app still holds (`still open`). Do, in this order: (a) list all sessions again, archived too, no filter, high limit, then `agent-hiccups listed`, no file (HIC-1.1); (b) delete it with app's delete tool; (c) within the hour, no new list in between, `agent-clean sessions <id> --yes`. Check: (c) says deleted; list made after (b) no longer holds session, and answer is `KEEP`. Why: 17 transcripts stayed on disk that way.
- **CLEAN-1.7** In: app said deleted, and CLEAN-1.6 (c) ran. Do: list all sessions again. One still there, also when it opens with its old messages: delete in app once more, list again; it stays: archive it there with session tool when loaded, else one `TODO` line. Check: list made after last delete does not hold it, or it is in `TODO`. Why: 2026-12-29, seven sessions reported deleted, nobody listed again; next day app still showed them, transcripts gone.
- **CLEAN-1.8** In: orphans (app record gone, transcript stays). Do: `agent-clean sessions --orphans [--days N] [--yes]` (N = 14; keep at 14 or more). Needs list from last hour (HIC-1.1: archived too, no filter, high limit, then `agent-hiccups listed`) that reaches back past N days, from connection that made those sessions (a list shows only its own), else it refuses: list again with higher limit. Stays: session older than every listed one (app may have cut list); one with no title when listed session works in its folder, a parent or child of it. Check: branch names are saved before each delete.

## 2. Branches

```
agent-clean branches
agent-clean branches --yes
```

- **CLEAN-2.1** In: approved rows are landed. Do: run first call: per repo, branches of deleted sessions and of this session, and `lessons/*` of kit clone (part 3). With name or `--drop`, add `--repo <path>` for another repo. `MERGED` (merge, squash or rebase) is removed by second call: worktree, local, remote. Check: second call names each.
- **CLEAN-2.2** In: each `LEFTOVER`, one at a time, in its own repo. Do: read its log and diff against default branch, then row below. Merge only on green checks. Red checks, conflict you cannot settle from code, refused delete or merge: keep it, one `TODO` line. Merge policy `ask` or `none`: open PR, owner merges. Open PR has branch as its base: retarget that PR first, or it closes. Check: merged PR number, dropped, or a `TODO` row.

| Leftover | Do |
|---|---|
| Finished work, or this retro's own changes | Land it: merge default branch in (no rebase), push, `agent-forge pr create`, `agent-forge pr land N`. No `agent-forge` here: `gh pr create`, then `gh pr checks N --watch --fail-fast && gh pr merge N --squash`. Security trigger (MAIN-3.1) still gets its review first |
| Replaced, or its idea was dropped | `agent-clean branches --drop <name> --yes`. Commits stay under `refs/agent-stack/dropped/` in this clone |
| Half done, someone else's work, or you cannot tell | Keep it, one `TODO` line |

- **CLEAN-2.3** In: all leftovers handled. Do: `agent-clean branches --yes` once more. Check: what landed is removed.

## 3. Kit clone

- **CLEAN-3.1** In: a leftover `lessons/*` branch in clone named in `kit-path` in kit folder. Do: check again no entry names project, host or person (public repo) and `git log --format='%ae %ce'` of branch shows only kit clone's public identity; then land it like CLEAN-2.2 with `gh`, in temporary worktree so clone stays on `main`. Conflict in `LESSONS-INBOX.md`: keep both sides. No push access: one `TODO` line. Other kit branches: not this step. Check: merged, or in `TODO`.

## 4. Report

- **CLEAN-4.1** In: parts 1 to 3 are done. Do: one table: Item (session or branch), Result (deleted, removed, landed as PR N, dropped, kept), Why. Check: kept items are also in `TODO`.
