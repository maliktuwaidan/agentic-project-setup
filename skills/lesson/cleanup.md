# Clean up (`/retro`, lesson skill part 4)

Runs by itself, in two moments. Part 1 (sessions): right after the inbox entries are written and the sessions are marked audited (`hiccups.md` part 6, steps 1 and 2), whether or not proposals are answered, applied or landed. Parts 2 to 4: last, once the approved rows are applied and landed (part 2 lands a leftover). Why: 2026-12-25, a session delete listed behind a PR waited 8.5 h and took 2 owner requests. The owner chose this (decision 46): do not ask before deleting a finished session, removing a dead branch or merging a green leftover. The script refuses what is not safe; never get around a `KEEP` by hand (`rm`, `git branch -D`, `--force`).

## 1. Sessions

```
agent-clean sessions
agent-clean sessions <id>... --yes
```

The first call lists audited sessions of every repo and the branches they used (`--project .` when the owner asked for this repo only). Archived sessions, `claude -p` runs and Desktop sessions with no match in a fresh session list are `KEEP`; the list is valid 1 hour (`hiccups.md` part 1). Name in the second call only sessions whose task is complete: the request is done or the owner dropped it, with no open question and no unfinished todo. Not sure: leave it out and say so. A merge-ready branch does not hold a session back: step 2 lands it.

- In the file for open rows (next point), write the session id, or its first 8 characters, next to its rows, also when no row is still true: without it the session stays `KEEP`.
- Open rows first: a session whose last `TODO` section is not clearly empty is `KEEP`, with the rows printed. Write each row that is still true to a lasting file: the project's open-items note or memory, `docs/lessons/inbox.md` for a lesson, never `/tmp` or a scratchpad. Then pass that file: `agent-clean sessions <id>... --open-saved <file> --yes`. No row is still true: note that in the same file. Why: 2026-12-24, seven sessions were deleted and their open rows were lost.
- An unclear "clean it up" covers only what you recommended, never a permanent delete you advised against: ask.
- Deleting is permanent: transcript, subagent transcripts, file history. The branch list is saved first. Audit results stay in `agent-hiccups`; token reports lose that session.
- A finished session whose only reason to stay is a missing audit (`not audited`, `changed after its audit`): audit it now (`hiccups.md`), then delete it. The running session stays for the next `/retro`.
- `~/.claude/history.jsonl` (your typed prompts) is not touched.
- A deleted session can still show in the Desktop app, with nothing to open: archive it there with the session tool when it is loaded, else one `TODO` line.
- Order for a session the app still holds (`still open`): (a) save a fresh list with archived sessions, `agent-hiccups listed --archived <file>` (`hiccups.md` part 1); (b) delete it with the app's delete tool; (c) within the hour, with no new list in between, `agent-clean sessions <id> --yes`. A list made after (b) no longer holds the session, and the answer is `KEEP`. Why: 17 transcripts stayed on disk that way.
- Orphans (the app record is gone, the transcript stays): `agent-clean sessions --orphans [--days N] [--yes]` (N = 14). It needs a list from the last hour with archived sessions (`agent-hiccups listed --archived`) that reaches back past N days, else it refuses: list again with a higher limit. N is 1 or more. A session with no title stays when a listed session works in its folder, a parent or a child of it. Branch names are saved before each delete. A list shows only the sessions of its own connection: use the list of the connection that made them, and keep N at 14 or more.

## 2. Branches

```
agent-clean branches
agent-clean branches --yes
```

The list holds, per repo, the branches of the deleted sessions and of this session, and `lessons/*` of the kit clone (part 3). With a name or `--drop`, add `--repo <path>` for another repo than this one. `MERGED` (merge, squash or rebase) is removed: worktree, local and remote. For each `LEFTOVER`, in its own repo, read its log and diff against the default branch, then:

| Leftover | Do |
|---|---|
| Finished work, or this retro's own changes | Land it: merge the default branch in (no rebase), push, `agent-forge pr create`, `agent-forge pr land N`. No `agent-forge` here: `gh pr create`, then `gh pr checks N --watch --fail-fast && gh pr merge N --squash`. A security trigger (`MAIN.md` 3) still gets its review first |
| Replaced, or its idea was dropped | `agent-clean branches --drop <name> --yes`. The commits stay under `refs/agent-stack/dropped/` in this clone |
| Half done, someone else's work, or you cannot tell | Keep it, one `TODO` line |

Merge only on green checks. Red checks or a conflict you cannot settle from the code: keep it, one `TODO` line. Merge policy `ask` or `none`: open the PR, the owner merges. Auto mode refuses a delete or merge: do not look for another way, one `TODO` line. An open PR that has the branch as its base: retarget that PR first, or it closes. One leftover at a time. Then run `agent-clean branches --yes` once more: what landed is removed.

## 3. Kit clone

The clone named in `~/.claude/agent-stack/kit-path`. A leftover `lessons/*` branch: check again that no entry names a project, host or person (public repo), then land it like step 2 with `gh`, in a temporary worktree so the clone stays on `main`. Conflict in `LESSONS-INBOX.md`: keep both sides. Other kit branches are not part of this step. No push access: one `TODO` line.

## 4. Report

One table: Item (session or branch), Result (deleted, removed, landed as PR N, dropped, kept), Why. Kept items also go in `TODO`.
