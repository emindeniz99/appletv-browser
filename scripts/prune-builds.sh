#!/bin/bash
# Lists, and with --yes deletes, build output whose worktree is gone: $WB_WORK_ROOT/DerivedData/<name>
# (and <name>-distribution) and $WB_WORK_ROOT/swiftpm/<name> (and tools-<name>), where <name> is a
# checkout's folder. Removing a worktree leaves them, 5 to 10 GB each; on 2026-12-22 there were
# 156 GB. All of it is made again by a build.
#   mise run prune-builds                 what would go, with sizes; deletes nothing
#   mise run prune-builds -- --yes        deletes it
#   scripts/prune-builds.sh --hint <GB>   one line when there is more than <GB>, else nothing; stops
#                                         measuring there (the merge gate runs it)
# Kept: every checkout `git worktree list` names, also one whose folder is missing at the moment,
# the merge gate's own (merge*), and anything that is not a plain folder.
# Environment: WB_WORK_ROOT (docs/testing.md, Work folder; default build/).
set -euo pipefail
export LC_ALL=C # a decimal point, whatever the region
root=$(cd "$(dirname "$0")/.." && pwd)
work=${WB_WORK_ROOT:-$root/build}
mode=list
limit=0
case "${1:-}" in
"") ;;
--yes) mode=delete ;;
--hint) mode=hint; limit=${2:?usage: scripts/prune-builds.sh --hint <GB>} ;;
*) echo "usage: scripts/prune-builds.sh [--yes | --hint <GB>]" >&2; exit 2 ;;
esac

# No list, no deleting: every folder would look abandoned.
listed=$(git -C "$root" worktree list --porcelain) || { echo "git worktree list failed; nothing done" >&2; exit 1; }
live=$(sed -n 's|^worktree .*/||p' <<<"$listed")
[ -n "$live" ] || { echo "git names no worktree; nothing done" >&2; exit 1; }

total=0
count=0
for folder in "$work"/DerivedData/* "$work"/swiftpm/*; do
    if [ ! -d "$folder" ] || [ -L "$folder" ]; then continue; fi
    name=$(basename "$folder")
    # The checkout's name: a folder's own name counts too, for a worktree called tools-x.
    checkout=${name#tools-}
    checkout=${checkout%-distribution}
    case "$checkout" in merge*) continue ;; esac
    if grep -qxF -e "$name" -e "$checkout" <<<"$live"; then continue; fi
    kb=$(du -sk "$folder" 2>/dev/null | cut -f1) || true
    total=$((total + ${kb:-0}))
    count=$((count + 1))
    if [ "$mode" = hint ]; then
        [ "$total" -le $((limit * 1024 * 1024)) ] || {
            echo "more than $limit GB of build output belongs to worktrees that are gone: mise run prune-builds"
            exit 0
        }
        continue
    fi
    printf '%6.1f GB  %s\n' "$(awk "BEGIN { print ${kb:-0} / 1048576 }")" "${folder#"$work"/}"
    [ "$mode" = list ] || rm -rf -- "$folder"
done
[ "$mode" != hint ] || exit 0
gb=$(awk "BEGIN { printf \"%.1f\", $total / 1048576 }")
if [ "$count" = 0 ]; then
    echo "no build output of a worktree that is gone"
elif [ "$mode" = delete ]; then
    echo "deleted $count folders, $gb GB"
else
    echo "$count folders, $gb GB, of worktrees that are gone; mise run prune-builds -- --yes deletes them"
fi
