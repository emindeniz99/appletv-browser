#!/bin/bash
# Whether the milestone check (scripts/full-check.sh) passed on the code a release would hold. The
# merge gate asks before it merges a release-please branch. Releases 0.5.0 to 0.8.0 went out with
# no full check after 2026-12-05, and two UI tests had been failing unseen.
#   scripts/gate/full-check-passed.sh unknown           what this checkout has that its commit does not
#   scripts/gate/full-check-passed.sh record <commit>   full-check.sh, when every step passed on it;
#                                                       exit 1 and say why when the checkout is on
#                                                       another commit or `unknown` names a file
#   scripts/gate/full-check-passed.sh check <commit>    exit 1 and say why, unless a check passed on
#                                                       that commit, or on an earlier one with only
#                                                       docs/ and root *.md files changed since
# A file git does not know counts too: the app and the UI tests build every source file in their folders,
# so one that nobody added was built and tested, and no release would hold it.
# The record is $WB_WORK_ROOT/full-check/passed (default build/), one line per pass.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
record=${WB_WORK_ROOT:-$root/build}/full-check/passed
# `git status` leaves out what an ignore rule matches, a contributor's own rules included, so the
# sources among those are asked for by name.
unknown() {
    git -C "$root" status --porcelain --untracked-files=all
    git -C "$root" ls-files --others --ignored --exclude-standard -- ':(glob)Browser/**/*.swift' \
        ':(glob)BrowserUITests/**/*.swift' ':(glob)TopShelf/**/*.swift' ':(glob)Packages/*/Sources/**/*.swift' \
        ':(glob)Packages/*/Tests/**/*.swift' | sed 's/^/!! /'
}
case "${1:-}" in
unknown) unknown ;;
record)
    commit=${2:?usage: full-check-passed.sh record <commit>}
    now=$(git -C "$root" rev-parse HEAD)
    if [ "$now" != "$commit" ]; then
        echo "not recorded for a release: the checkout went from ${commit:0:8} to ${now:0:8} during the check" >&2
        exit 1
    fi
    files=$(unknown)
    if [ -n "$files" ]; then
        echo "not recorded for a release: the checkout has files that ${commit:0:8} does not (commit or remove them):" >&2
        printf '%s\n' "$files" >&2
        exit 1
    fi
    mkdir -p "$(dirname "$record")"
    printf '%s %s\n' "$commit" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$record"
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
*) echo "usage: scripts/gate/full-check-passed.sh unknown | record <commit> | check <commit>" >&2; exit 2 ;;
esac
