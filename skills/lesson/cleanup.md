# Clean up (last step of `/retro`, lesson skill part 4)

Runs by itself when the retro is done: proposals answered, approved ones applied and committed. The owner chose this (decision 46): do not ask before deleting a finished session, removing a dead branch or merging a green leftover. The script refuses what is not safe; never get around a `KEEP` by hand (`rm`, `git branch -D`, `--force`).

## 1. Sessions

```
agent-clean sessions --project .
agent-clean sessions <id>... --yes
```

The first call lists audited sessions and the branches they used. Name in the second call only sessions whose task is complete: the request is done or the owner dropped it, with no open question and no unfinished todo. Not sure: leave it out and say so. A merge-ready branch does not hold a session back: step 2 lands it.

- Deleting is permanent: transcript, subagent transcripts, file history. The branch list is saved first. Audit results stay in `agent-hiccups`; token reports lose that session.
- The running session stays; the next `/retro` audits and deletes it.
- A session shown in the Claude Desktop app: archive it there when a session tool is loaded, else one `TODO` line.

## 2. Branches of this repo

```
agent-clean branches
agent-clean branches --yes
```

The list holds the branches of the deleted sessions and of this session. `MERGED` (merge, squash or rebase) is removed: worktree, local and remote. For each `LEFTOVER`, read its log and diff against the default branch, then:

| Leftover | Do |
|---|---|
| Finished work, or this retro's own changes | Land it: merge the default branch in (no rebase), push, `agent-forge pr create`, `agent-forge pr land N`. No `agent-forge` here: `gh pr create`, then `gh pr checks N --watch --fail-fast && gh pr merge N --squash`. A security trigger (`MAIN.md` 3) still gets its review first |
| Replaced, or its idea was dropped | `agent-clean branches --drop <name> --yes`. The commits stay under `refs/agent-stack/dropped/` in this clone |
| Half done, or you cannot tell | Keep it, one `TODO` line |

Merge only on green checks. Red checks or a conflict you cannot settle from the code: keep it, one `TODO` line. Merge policy `ask` or `none`: open the PR, the owner merges. One leftover at a time. Then run `agent-clean branches --yes` once more: what landed is removed.

## 3. Kit clone

Only when `~/.claude/agent-stack/kit-path` names a clone with `lessons/*` branches:

```
agent-clean branches --repo "$(cat ~/.claude/agent-stack/kit-path)" --yes
```

A leftover `lessons/*` branch: check again that no entry names a project, host or person (public repo), then land it like step 2 with `gh`, in a temporary worktree so the clone stays on `main`. Conflict in `LESSONS-INBOX.md`: keep both sides. Other kit branches are not part of this step. No push access: one `TODO` line.

## 4. Report

One table: Item (session or branch), Result (deleted, removed, landed as PR N, dropped, kept), Why. Kept items also go in `TODO`.
