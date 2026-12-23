#!/bin/bash
# Merges a branch into main the one checked way, so main only ever holds merges that passed:
#   1. a real merge commit (--no-ff) of the branch onto origin/main, in a scratch worktree, so
#      this checkout and its uncommitted work are never touched;
#   2. `mise run lint` and `mise run test:scripts`; `mise run build:tools` when the merge touches scripts/blocklists/ or
#      Packages/BrowserCore/; then a Release build for the Apple TV, the BrowserCore package
#      tests and a compile of the UI tests (a Debug build-for-testing for the simulator) at the
#      same time, stopping all when one fails (only the lint when the merge changes nothing but
#      docs/ and root *.md files);
#   3. only if every step passes: push to origin main and fast-forward this checkout;
#   4. with --install, put the merged build on the TV (scripts/device/install.sh).
#   With --e2e, step 2 also builds Release for the simulator, UI tests included (build-for-testing,
#   in place of the Debug compile of the UI tests), and runs the phone remote's quick
#   tier (mise run e2e:quick) in a simulator of its own, deleted afterwards: for a branch that
#   touches the remote, the panel, the loader or profiles (docs/testing.md#merging-a-branch;
#   scripts/gate/e2e-step.sh).
#   With --ui-smoke, after the builds and before the e2e checks, it runs the UI test cases in
#   scripts/gate/ui-smoke.txt on the gate's own UI test build (the Debug one, or with --e2e the
#   Release simulator build; no second build) in a pool simulator: for a branch that touches
#   page-world scripts, windows or the video shim (scripts/gate/ui-smoke-step.sh; it needs
#   devlock, as the pool does).
#   A release-please branch is merged only when a full check passed on main's code
#   (scripts/gate/full-check-passed.sh).
# Usage: scripts/merge-gate.sh <branch> [-m "<merge subject>"] [--install] [--e2e] [--ui-smoke] [--continue]
#   --continue  the merge stopped on conflicts and you finished it by hand in merge-held/<branch>
#               (commit included), or a step failed after it; start again at the lint. It stops when
#               that folder holds another branch's merge, or anything not committed.
#   What is pushed is the commit that was tested: the gate stops when the worktree's files or its
#   HEAD changed while the steps ran.
#   Run it in the background: it takes about 70 s (lint, then build and tests side by side).
#   Before the e2e checks it waits for the one-minute load average to fall under 2 x the cores
#   (scripts/gate/wait-for-quiet.mts), at most 15 minutes, then runs them anyway. It watches the
#   load while they run (scripts/gate/watch-load.mts): a failure while the load reached the limit
#   gets one more run on a new simulator, and a second one fails the gate as not yet a verdict.
# Environment: WB_WORK_ROOT (docs/testing.md, Work folder; default build/), where the worktree,
# DerivedData, SwiftPM build and compile cache (scripts/xcodebuild.sh) go; WB_ATV_UDID with
# --install; WB_GATE_LOAD_MAX and WB_GATE_LOAD_WAIT_S (the e2e's load limit and longest wait). Locks (scripts/lock.sh): "merge-gate"
# (the whole run), "xcode-build", "native-tests" and, with --install, "appletv".
# The "merge-gate" ttl is 7200 s. devlock's ttl stops nothing, but a gate that waits for a holder
# past its ttl stops at once with exit 3 instead of waiting. --e2e gates took up to 58.7 min with
# one e2e run (devlock's log, 2026-11-06 to 2026-11-21); the second run after a busy failure adds
# up to 15 min of waiting, a new simulator and up to 10 min of checks, about 84 min in all. Two
# hours covers that with a margin, and a gate that hangs still shows as stale after it.
# Logs: $WB_WORK_ROOT/merge-logs/<step>.log, written again by every run; a failed step's log is
# also kept as merge-logs/failed/<time>-<branch>-<step>.log (scripts/gate/keep-log.sh).
set -euo pipefail
# One gate at a time: every run uses the same worktree, so a second run waits for the first
# (the "merge-gate" lock) instead of deleting the worktree under it. Without devlock nothing
# waits: run one gate at a time.
if [ -z "${WB_MERGE_GATE_LOCKED:-}" ]; then
    WB_MERGE_GATE_LOCKED=1 exec "$(dirname "$0")/lock.sh" run merge-gate "merge gate: $*" 7200 -- "$0" "$@"
fi
root=$(cd "$(dirname "$0")/.." && pwd)
xcstrings_driver="/usr/bin/python3 -I scripts/git/merge-xcstrings.py %O %A %B %P"
work=${WB_WORK_ROOT:-$root/build}
tree="$work/merge-worktree"
derived="$work/DerivedData/merge"
swiftpm="$work/swiftpm/merge"
logs="$work/merge-logs"

branch=""
subject=""
install=0
e2e=0
ui_smoke=0
resume=0
while [ $# -gt 0 ]; do
    case "$1" in
    -m) subject=$2; shift ;;
    --install) install=1 ;;
    --e2e) e2e=1 ;;
    --ui-smoke) ui_smoke=1 ;;
    --continue) resume=1 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) branch=$1 ;;
    esac
    shift
done
[ -n "$branch" ] || { echo "usage: scripts/merge-gate.sh <branch> [-m subject] [--install] [--e2e] [--ui-smoke] [--continue]" >&2; exit 2; }
# A merge that stopped on conflicts waits in a folder of its own branch until --continue. The
# next queued gate starts from a fresh worktree at $tree, and on 2026-12-18 it removed a
# conflicted merge left there two seconds after that run let go of the lock.
held="$work/merge-held/${branch//\//-}"
# The smoke claims its simulator from the pool, which only devlock's locks keep: say so now, not
# after the builds.
if [ "$ui_smoke" = 1 ] && ! command -v devlock >/dev/null 2>&1; then
    echo "--ui-smoke needs the simulator pool, and the pool needs devlock (docs/testing.md#the-simulator-pool)" >&2
    exit 2
fi
[ "$install" = 0 ] || : "${WB_ATV_UDID:?Set WB_ATV_UDID to the Apple TV UDID for --install}"

# A non-interactive shell can have Homebrew's older Bun ahead of the one mise.toml pins, even
# inside `mise run` (2026-11-08: `bun check` did not exist there and lint:ts failed).
PATH="$(mise -C "$root" where bun)/bin:$PATH"
mkdir -p "$logs"
# Every run writes the same log files, so a failed step's log is copied under a name of its own
# before the gate stops, and the message names the copy: a rerun overwrote the only log of a
# failure on 2026-11-16 (docs/bugs/2026-11-16-e2e-quick-agent-access-no-answer.md).
kept() { "$root/scripts/gate/keep-log.sh" "$logs/$1.log" "$branch"; }

if [ "$resume" = 0 ]; then
    git -C "$root" fetch -q origin
    # A release needs the whole milestone check, not only what this gate runs.
    case "${branch#origin/}" in
    release-please--*) "$root/scripts/gate/full-check-passed.sh" check origin/main || exit 1 ;;
    esac
    if [ -d "$tree" ]; then git -C "$root" worktree remove --force "$tree"; fi
    git -C "$root" worktree add -q --detach "$tree" origin/main
    # Whose merge this is, in the worktree's own git folder, which moves with it (--continue).
    printf '%s\n' "$branch" >"$(git -C "$tree" rev-parse --absolute-git-dir)/wb-gate-branch"
    [ -n "$subject" ] || subject="Merge branch '$branch'"
    # String Catalogs merge key by key (.gitattributes), so two branches adding strings do not
    # conflict.
    if ! git -C "$tree" -c merge.xcstrings.driver="$xcstrings_driver" merge --no-ff -q -m "$subject" "$branch"; then
        mkdir -p "$work/merge-held"
        if [ -d "$held" ]; then git -C "$root" worktree remove --force "$held"; fi
        git -C "$root" worktree move "$tree" "$held"
        echo "CONFLICTS in $held:" >&2
        git -C "$held" diff --name-only --diff-filter=U >&2
        echo "Resolve them there, commit, then run again with --continue." >&2
        exit 1
    fi
elif [ -d "$held" ]; then
    # Back to where the builds and their caches expect it; this run holds the lock now.
    if [ -d "$tree" ]; then git -C "$root" worktree remove --force "$tree"; fi
    git -C "$root" worktree move "$held" "$tree"
fi
[ -d "$tree" ] || { echo "no merge of $branch to continue: neither $held nor $tree is there" >&2; exit 1; }
[ -z "$(git -C "$tree" diff --name-only --diff-filter=U)" ] || { echo "unresolved conflicts in $tree" >&2; exit 1; }
if [ "$resume" = 1 ]; then
    # A gate that failed after its merge leaves the worktree, and it may be another branch's.
    merged=$(cat "$(git -C "$tree" rev-parse --absolute-git-dir)/wb-gate-branch" 2>/dev/null || true)
    if [ -n "$merged" ] && [ "$merged" != "$branch" ]; then
        echo "$tree holds the merge of $merged, not of $branch; run the gate for $branch without --continue" >&2; exit 1
    fi
    git -C "$tree" merge-base --is-ancestor "$branch" HEAD || {
        echo "the merge in $tree does not hold $branch as it is now; commit the merge there, or run without --continue" >&2
        exit 1
    }
fi
# The steps read the worktree's files and the push sends a commit: they must be the same
# (docs/bugs/2026-12-22-merge-gate-continue-pushes-other-than-it-tested.md).
unsaved=$(git -C "$tree" status --porcelain)
[ -z "$unsaved" ] || { printf 'not committed in %s, so not what would be pushed:\n%s\n' "$tree" "$unsaved" >&2; exit 1; }
tested=$(git -C "$tree" rev-parse HEAD)
git -C "$tree" log --oneline -1

# Docs-only fast path: when the merge changes nothing but files under docs/ and Markdown files at
# the root, no build or test reads them, so only the lint runs (and --install has nothing new to
# put on the TV). Any other file, or no file at all, takes the full path. --no-renames lists both
# sides of a move, so moving code into docs/ still counts as a code change.
docs_only=0
changed=$(git -C "$tree" diff --name-only --no-renames origin/main HEAD)
code=$(printf '%s\n' "$changed" | grep -vE '^(docs/.+|[^/]+\.md)$' | head -1 || true)
if [ -n "$changed" ] && [ -z "$code" ]; then
    docs_only=1
    echo "path: docs only ($(printf '%s\n' "$changed" | wc -l | tr -d ' ') files under docs/ or root *.md): lint, no build or tests"
else
    echo "path: full (${code:-no changed files}): lint, Release build, package tests, UI test compile$([ "$ui_smoke" = 0 ] || echo ", UI smoke")"
fi

# What git ignores but a build needs: the signing team, this machine's mise env, the bundled
# block lists and PDF.js (docs/testing.md, A new worktree).
if ! "$root/scripts/worktree-inputs.sh" "$tree" >"$logs/inputs.log" 2>&1; then
    tail -20 "$logs/inputs.log"; echo "INPUTS FAILED (log: $(kept inputs))"; exit 1
fi

started=$(date +%s)
if ! mise -C "$tree" run lint >"$logs/lint.log" 2>&1; then
    tail -30 "$logs/lint.log"; echo "LINT FAILED (log: $(kept lint))"; exit 1
fi
echo "lint ok ($(($(date +%s) - started)) s)"

# The scripts' own tests run in CI's "Scripts' tests" step and nowhere in the gate, so a merge
# that broke one reached main with every gate step green: test_alerts.py counted the app's
# marked lists, Video Streams added a third, and main's CI failed for four merges (2026-12-18).
started=$(date +%s)
if ! mise -C "$tree" run test:scripts >"$logs/test-scripts.log" 2>&1; then
    grep -E 'FAIL|Error|\(fail\)' "$logs/test-scripts.log" | head -20 || true
    echo "SCRIPTS' TESTS FAILED (log: $(kept test-scripts))"; exit 1
fi
echo "scripts' tests ok ($(($(date +%s) - started)) s)"

# The block list tools link BrowserBlocking but are a package of their own, so neither the app
# build nor the package tests compile them: a change to either side could break the next
# `mise run blocklists` unseen (2026-11-09, e13edd9).
if [ "$docs_only" = 0 ] && grep -qE '^(scripts/blocklists/|Packages/BrowserCore/)' <<<"$changed"; then
    started=$(date +%s)
    if ! mise -C "$tree" run build:tools >"$logs/tools.log" 2>&1; then
        grep -E 'error:' "$logs/tools.log" | head -20 || true; echo "TOOLS BUILD FAILED (log: $(kept tools))"; exit 1
    fi
    echo "tools ok ($(($(date +%s) - started)) s)"
fi

if [ "$docs_only" = 0 ]; then
    # The Release build and the package tests run at the same time, each under its own lock
    # (xcode-build, native-tests). Job control gives each its own process group, so when one fails
    # the other is stopped as a whole: devlock, when installed, then stops what it started and frees
    # its slot.
    set -m
    started=$(date +%s)
    "$root/scripts/lock.sh" run xcode-build "merge gate: $branch" 1800 -- env WB_WORK_ROOT="$work" \
        "$tree/scripts/xcodebuild.sh" -project "$tree/Browser.xcodeproj" -scheme Browser -configuration Release \
        -destination 'generic/platform=tvOS' -derivedDataPath "$derived" -allowProvisioningUpdates build \
        >"$logs/build.log" 2>&1 &
    build=$!
    mise -C "$tree" run test -- --scratch-path "$swiftpm" >"$logs/test.log" 2>&1 &
    tests=$!
    # The UI tests are a target that neither the Release build nor the package tests compile: two
    # merges that crossed broke them on main, and nothing noticed until an agent's next UI run
    # (2026-11-15, TapToClickUITests calling helpers another merge had moved). A Debug
    # build-for-testing for the simulator compiles them, the app's sources mostly from the shared
    # compile cache. With --e2e the Release simulator build below is a build-for-testing instead.
    uitests=""
    if [ "$e2e" = 0 ]; then
        "$root/scripts/lock.sh" run xcode-build "merge gate: UI tests of $branch" 1800 -- env WB_WORK_ROOT="$work" \
            "$tree/scripts/xcodebuild.sh" -project "$tree/Browser.xcodeproj" -scheme Browser -configuration Debug \
            -destination 'generic/platform=tvOS Simulator' ARCHS=arm64 -derivedDataPath "$derived-uitests" \
            build-for-testing >"$logs/uitests.log" 2>&1 &
        uitests=$!
    fi
    stop_jobs() { for job in $build $tests $uitests; do kill -TERM -- -"$job" 2>/dev/null || true; done; }
    trap stop_jobs EXIT
    while [ -n "$build$tests$uitests" ]; do
        sleep 1
        if [ -n "$build" ] && ! kill -0 "$build" 2>/dev/null; then
            if ! wait "$build"; then
                grep -E 'error:' "$logs/build.log" | head -20 || true; echo "BUILD FAILED (log: $(kept build))"; exit 1
            fi
            echo "build ok ($(($(date +%s) - started)) s, lock wait included)"; build=""
        fi
        if [ -n "$uitests" ] && ! kill -0 "$uitests" 2>/dev/null; then
            if ! wait "$uitests"; then
                grep -E 'error:' "$logs/uitests.log" | sort -u | head -20 || true
                echo "UI TESTS DO NOT COMPILE (log: $(kept uitests))"; exit 1
            fi
            echo "UI tests compile ($(($(date +%s) - started)) s, lock wait included)"; uitests=""
        fi
        if [ -n "$tests" ] && ! kill -0 "$tests" 2>/dev/null; then
            if ! wait "$tests"; then
                grep -E '✘|error:|failed' "$logs/test.log" | head -30 || true; echo "TESTS FAILED (log: $(kept test))"; exit 1
            fi
            echo "tests ok ($(($(date +%s) - started)) s, lock wait included)"; tests=""
            grep -E 'Test run with' "$logs/test.log" || true
        fi
    done
    trap - EXIT
    set +m
    if pgrep -x xctest >/dev/null; then echo "warning: an xctest process is still running" >&2; fi
fi

if [ "$e2e" = 1 ] && [ "$docs_only" = 0 ]; then
    if ! "$root/scripts/lock.sh" run xcode-build "merge gate: simulator build of $branch" 1800 -- env WB_WORK_ROOT="$work" \
        "$tree/scripts/xcodebuild.sh" -project "$tree/Browser.xcodeproj" -scheme Browser -configuration Release \
        -destination 'generic/platform=tvOS Simulator' -derivedDataPath "$derived-sim" build-for-testing \
        >"$logs/sim-build.log" 2>&1; then
        grep -E 'error:' "$logs/sim-build.log" | sort -u | head -20 || true
        echo "SIMULATOR BUILD FAILED, app or UI tests (log: $(kept sim-build))"; exit 1
    fi
    echo "simulator build ok, UI tests included"
fi

# The UI smoke runs on the UI test build above: the Debug one, or with --e2e the Release simulator
# build. It is this checkout's script, as the e2e step is; the cases come from the merged tree.
if [ "$ui_smoke" = 1 ] && [ "$docs_only" = 1 ]; then
    echo "UI smoke skipped: only docs changed, so the app and its UI tests are the same as before the merge"
elif [ "$ui_smoke" = 1 ]; then
    if [ "$e2e" = 1 ]; then smoke_build=("$derived-sim" Release); else smoke_build=("$derived-uitests" Debug); fi
    started=$(date +%s)
    "$root/scripts/gate/ui-smoke-step.sh" "$tree" "${smoke_build[@]}" "$logs" "$branch"
    echo "UI smoke ok ($(($(date +%s) - started)) s, lock waits included)"
fi

if [ "$e2e" = 1 ] && [ "$docs_only" = 0 ]; then
    # The checks have timeouts of seconds and fail at random on a busy Mac
    # (docs/bugs/2026-11-15-e2e-fails-under-heavy-load.md), and the load can rise after they start
    # (docs/bugs/2026-11-21-e2e-load-rises-during-run.md). The step waits for a quiet Mac, watches
    # the load during the checks, and runs them once more when they failed on a busy Mac. It is
    # this checkout's script, not the merged tree's, so a branch cannot change how it is judged.
    "$root/scripts/gate/e2e-step.sh" "$tree" "$derived-sim/Build/Products/Release-appletvsimulator/Browser.app" "$logs" "$branch"
fi

# New files are left out here: a step may write a report beside the sources, but none may change them.
unsaved=$(git -C "$tree" status --porcelain --untracked-files=no)
if [ -n "$unsaved" ] || [ "$(git -C "$tree" rev-parse HEAD)" != "$tested" ]; then
    printf 'NOT PUSHED: %s changed while the steps ran, so what passed is not what it holds now:\n%s\n' \
        "$tree" "${unsaved:-another commit}" >&2
    exit 1
fi
git -C "$tree" push -q origin "$tested:refs/heads/main"
echo "pushed $(git -C "$tree" rev-parse --short "$tested") to main"
if git -C "$root" merge -q --ff-only origin/main 2>/dev/null; then
    echo "this checkout fast-forwarded"
else
    echo "warning: this checkout could not fast-forward (local changes?); pull it yourself" >&2
fi

if [ "$install" = 1 ] && [ "$docs_only" = 1 ]; then
    echo "install skipped: only docs changed, so the app is the same as before the merge"
elif [ "$install" = 1 ]; then
    WB_DERIVED_DATA="$derived" WB_WORK_ROOT="$work" "$root/scripts/lock.sh" run appletv "merge gate: install $branch" 900 -- \
        "$tree/scripts/device/install.sh"
fi
git -C "$root" worktree remove --force "$tree"
# Removed worktrees leave their build output behind, 156 GB of it by 2026-12-22. Last and never a
# failure: the merge is in main.
"$root/scripts/prune-builds.sh" --hint 20 || true
