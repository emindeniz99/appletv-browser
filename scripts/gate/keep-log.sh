#!/bin/bash
# Keeps a failed step's log under a name of its own and prints that name:
#   scripts/gate/keep-log.sh <log> <label>
# copies <log> to failed/<UTC time>-<label>-<log's name> in the log's folder. The merge gate and
# the milestone check write each step's log to the same file on every run, so a rerun overwrote
# the only record of a failure (2026-11-16: the e2e log of
# docs/bugs/2026-11-16-e2e-quick-agent-access-no-answer.md). <label> says whose run it was, such
# as the branch; characters other than letters, digits, `.`, `_` and `-` become `-`. Nothing
# removes the kept copies: delete the folder when they are no longer wanted.
set -euo pipefail
[ $# = 2 ] || { echo "usage: scripts/gate/keep-log.sh <log> <label>" >&2; exit 2; }
log=$1
label=$(printf '%s' "$2" | tr -c 'A-Za-z0-9._-' '-')
dir="$(dirname "$log")/failed"
mkdir -p "$dir"
kept="$dir/$(date -u +%Y-%m-%dT%H%M%SZ)-$label-$(basename "$log")"
# Two failures within a second (the gate stops at the first, but a caller may keep several).
n=1
while [ -e "$kept" ]; do
    n=$((n + 1))
    kept="$dir/$(date -u +%Y-%m-%dT%H%M%SZ)-$label-$n-$(basename "$log")"
done
if [ -e "$log" ]; then cp "$log" "$kept"; else echo "(no log was written: $log)" >"$kept"; fi
printf '%s\n' "$kept"
