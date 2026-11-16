#!/bin/bash
# Merges a branch into main the one checked way, so main only ever holds merges that passed:
#   1. a real merge commit (--no-ff) of the branch onto origin/main, in a scratch worktree, so
#      this checkout and its uncommitted work are never touched;
#   2. `mise run lint`; `mise run build:tools` when the merge touches scripts/blocklists/ or
#      Packages/BrowserCore/; then a Release build for the Apple TV, the BrowserCore package
#      tests and a compile of the UI tests (a Debug build-for-testing for the simulator) at the
#      same time, stopping all when one fails (only the lint when the merge changes nothing but
#      docs/ and root *.md files);
#   3. only if every step passes: push to origin main and fast-forward this checkout;
#   4. with --install, put the merged build on the TV (scripts/device/install.sh).
#   With --e2e, step 2 also builds Release for the simulator, UI tests included (build-for-testing,
#   in place of the Debug compile of the UI tests), and runs the phone remote's quick
#   tier (mise run e2e:quick) in a simulator of its own, deleted afterwards: for a branch that
#   touches the remote, the panel, the loader or profiles (docs/testing.md#merging-a-branch).
# Usage: scripts/merge-gate.sh <branch> [-m "<merge subject>"] [--install] [--e2e] [--continue]
#   --continue  the merge stopped on conflicts and you finished it by hand in the worktree
#               (commit included); start again at the lint.
#   Run it in the background: it takes about 70 s (lint, then build and tests side by side).
#   Before the e2e checks it waits for the one-minute load average to fall under 2 x the cores
#   (scripts/gate/wait-for-quiet.mts), at most 15 minutes, then runs them anyway with a WARNING.
# Environment: WB_WORK_ROOT (docs/testing.md, Work folder; default build/), where the worktree,
# DerivedData, SwiftPM build and compile cache (scripts/xcodebuild.sh) go; WB_ATV_UDID with
# --install; WB_GATE_LOAD_MAX and WB_GATE_LOAD_WAIT_S (the e2e's load limit and longest wait). Locks (scripts/lock.sh): "merge-gate"
# (the whole run), "xcode-build", "native-tests" and, with --install, "appletv".
# Logs: $WB_WORK_ROOT/merge-logs/<step>.log, written again by every run; a failed step's log is
# also kept as merge-logs/failed/<time>-<branch>-<step>.log (scripts/gate/keep-log.sh).
set -euo pipefail
# One gate at a time: every run uses the same worktree, so a second run waits for the first
# (the "merge-gate" lock) instead of deleting the worktree under it. Without devlock nothing
# waits: run one gate at a time.
if [ -z "${WB_MERGE_GATE_LOCKED:-}" ]; then
    WB_MERGE_GATE_LOCKED=1 exec "$(dirname "$0")/lock.sh" run merge-gate "merge gate: $*" 3600 -- "$0" "$@"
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
resume=0
while [ $# -gt 0 ]; do
    case "$1" in
    -m) subject=$2; shift ;;
    --install) install=1 ;;
    --e2e) e2e=1 ;;
    --continue) resume=1 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) branch=$1 ;;
    esac
    shift
done
[ -n "$branch" ] || { echo "usage: scripts/merge-gate.sh <branch> [-m subject] [--install] [--e2e] [--continue]" >&2; exit 2; }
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
    if [ -d "$tree" ]; then git -C "$root" worktree remove --force "$tree"; fi
    git -C "$root" worktree add -q --detach "$tree" origin/main
    [ -n "$subject" ] || subject="Merge branch '$branch'"
    # String Catalogs merge key by key (.gitattributes), so two branches adding strings do not
    # conflict.
    if ! git -C "$tree" -c merge.xcstrings.driver="$xcstrings_driver" merge --no-ff -q -m "$subject" "$branch"; then
        echo "CONFLICTS in $tree:" >&2
        git -C "$tree" diff --name-only --diff-filter=U >&2
        echo "Resolve them there, commit, then run again with --continue." >&2
        exit 1
    fi
fi
[ -z "$(git -C "$tree" diff --name-only --diff-filter=U)" ] || { echo "unresolved conflicts in $tree" >&2; exit 1; }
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
    echo "path: full (${code:-no changed files}): lint, Release build, package tests, UI test compile"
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

# The block list tools link BrowserBlocking but are a package of their own, so neither the app
# build nor the package tests compile them: a change to either side could break the next
# `mise run blocklists` unseen (2026-11-09, e13edd9).
if [ "$docs_only" = 0 ] && printf '%s\n' "$changed" | grep -qE '^(scripts/blocklists/|Packages/BrowserCore/)'; then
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
    sim=$(xcrun simctl create "MergeGate-e2e" "Apple TV 4K (2nd generation)" com.apple.CoreSimulator.SimRuntime.tvOS-27-2)
    trap 'xcrun simctl shutdown "$sim" >/dev/null 2>&1; xcrun simctl delete "$sim"' EXIT
    xcrun simctl boot "$sim"
    xcrun simctl bootstatus "$sim" -b >/dev/null
    xcrun simctl install "$sim" "$derived-sim/Build/Products/Release-appletvsimulator/Browser.app"
    # The checks have timeouts of seconds and failed at random at load averages of 41 and up
    # (docs/bugs/2026-11-15-e2e-fails-under-heavy-load.md), so wait for a quieter Mac first. A Mac
    # that stays busy for 15 minutes does not stop the gate: the checks run, with a WARNING, and a
    # failure is then reported as possibly caused by the load.
    loaded=0
    bun "$tree/scripts/gate/wait-for-quiet.mts" || loaded=1
    echo "e2e starts at load average $(sysctl -n vm.loadavg | tr -d '{}' | xargs)"
    if ! mise -C "$tree" run e2e:quick -- --sim "$sim" >"$logs/e2e.log" 2>&1; then
        grep -E '^FAIL|checks passed' "$logs/e2e.log" || true
        echo "e2e ended at load average $(sysctl -n vm.loadavg | tr -d '{}' | xargs)"
        [ "$loaded" = 0 ] || echo "WARNING: the e2e ran on a busy Mac (see the [load] lines): run the gate again before trusting this failure"
        echo "E2E FAILED (log: $(kept e2e))"; exit 1
    fi
    grep -E 'checks passed' "$logs/e2e.log" || true
    echo "e2e ended at load average $(sysctl -n vm.loadavg | tr -d '{}' | xargs)"
fi

git -C "$tree" push -q origin HEAD:main
echo "pushed $(git -C "$tree" rev-parse --short HEAD) to main"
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
