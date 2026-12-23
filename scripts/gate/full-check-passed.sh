#!/bin/bash
# Whether the milestone check (scripts/full-check.sh) passed on the code a release would hold. The
# merge gate asks before it merges a release-please branch. Releases 0.5.0 to 0.8.0 went out with
# no full check after 2026-12-05, and two UI tests had been failing unseen.
#   scripts/gate/full-check-passed.sh record            full-check.sh, when every step passed
#   scripts/gate/full-check-passed.sh check <commit>    exit 1 and say why, unless a check passed on
#                                                       that commit, or on an earlier one with only
#                                                       docs/ and root *.md files changed since
# The record is $WB_WORK_ROOT/full-check/passed (default build/), one line per pass.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
record=${WB_WORK_ROOT:-$root/build}/full-check/passed
case "${1:-}" in
record)
    mkdir -p "$(dirname "$record")"
    printf '%s %s\n' "$(git -C "$root" rev-parse HEAD)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$record"
    ;;
check)
    commit=$(git -C "$root" rev-parse --verify -q "${2:?usage: full-check-passed.sh check <commit>}^{commit}")
    last=""
    while read -r passed when; do
        git -C "$root" merge-base --is-ancestor "$passed" "$commit" 2>/dev/null || continue
        last="$passed $when"
        code=$(git -C "$root" diff --name-only --no-renames "$passed" "$commit" | grep -vE '^(docs/.+|[^/]+\.md)$' || true)
        [ -n "$code" ] || { echo "full check passed on ${passed:0:8} ($when)"; exit 0; }
    done < <(cat "$record" 2>/dev/null || true)
    echo "no full check has passed on the code of ${commit:0:8}${last:+ (the last one before it: ${last:0:8}, ${last#* })}" >&2
    echo "run mise run full-check on that commit, then this gate again" >&2
    exit 1
    ;;
*) echo "usage: scripts/gate/full-check-passed.sh record | check <commit>" >&2; exit 2 ;;
esac
