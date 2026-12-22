# The merge gate's --continue can push something other than what it tested

Status: fixed (c0d7924f)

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

## Fix

The gate stops when the worktree holds anything not committed, notes the
commit it starts with, and at the end pushes that commit, and only when the
worktree still is that commit. A file or a commit that changes while the
steps run stops it too. With `--continue` it also compares the branch the
merge was made for, which it now writes into the worktree's own git folder,
and that the branch as it is now is in the merge.

Tests: `scripts/gate/merge-gate.test.mts` runs a copy of the gate in a
temporary repository with a bare origin beside it. Four of its six cases
fail with the gate as it was; in two of them it pushed the merge without
the edit, and another branch's merge under this one's name.
