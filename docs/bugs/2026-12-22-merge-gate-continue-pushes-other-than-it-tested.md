# The merge gate's --continue can push something other than what it tested

Status: open

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L8), low. Line
numbers are main `70ccaf23`.

## What happens

`scripts/merge-gate.sh <branch> --continue` picks up a merge finished by
hand. Two mistakes get past it:

- **Work left uncommitted.** The lint, the builds and the tests read the
  worktree's files. The push sends `HEAD`. When the merge is committed and
  one more edit follows it without a commit, the gate tests the files with
  the edit and pushes the merge without it. Main then holds a merge that
  did not pass, and the worktree with the edit is deleted at the end.
- **Another branch's worktree.** A gate that fails after its merge (a
  failed lint or test) leaves the worktree behind. `--continue` for a
  branch that has no held merge takes that worktree as it is and never
  compares it with the branch it was given. It gates and pushes the other
  branch's merge.

There is no outside attacker. An agent's or a person's slip is enough, and
the gate exists to catch those.

## Cause

`scripts/merge-gate.sh:112-117` checks only for unresolved conflicts. The
push is at `:255`.

## Suggested fix (small)

After `--continue`, stop unless `git status --porcelain` in the worktree is
empty and `git merge-base --is-ancestor "$branch" HEAD` holds. Stop when
neither a held merge nor a worktree exists. `scripts/gate/merge-gate.test.mts`
gets a case for each.

## To confirm

Read from the script, not run.
