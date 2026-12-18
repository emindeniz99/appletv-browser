#!/bin/bash
# The merge gate's UI smoke step (scripts/merge-gate.sh --ui-smoke): the UI test cases in the
# merged tree's scripts/gate/ui-smoke.txt, on the gate's own UI test build, in a pool simulator.
#   scripts/gate/ui-smoke-step.sh <merged worktree> <DerivedData> <Debug|Release> <log folder> <branch>
# It builds nothing: the merged tree's scripts/ui/only.sh runs the cases with test-without-building
# on <DerivedData>, each class on a fresh install, with the merged tree's test server. The UI tests
# do not run in the gate otherwise, and on 2026-12-16 a change that failed two PageIsolationTests
# sat on main for a day (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md).
# A case passes only on its own "passed" line in xcodebuild's output, so a case that did not run
# (renamed, or the test runner never started) fails too. The simulator is claimed from the pool for
# each run and released right after it, so none is held while the step waits.
# Judged as the e2e step is (e2e-step.sh), by watch-load.mts: a failure with the load under the
# limit throughout is the branch's, and the step stops. A failure while the load reached the limit
# keeps its log, waits for a quiet Mac (wait-for-quiet.mts, at most 15 minutes) and runs the failed
# cases once more. A pass then counts, and the output names the cases that needed the second run.
# A second failure stops the step. When every assertion that failed the second time also failed the
# first time, word for word, the step calls it the branch's whatever the load: on 2026-12-18 a
# branch that showed the page a replaced getGamepads failed three PageIsolationTests the same way
# twice, and the step called it "not yet a verdict" because the Mac was busy.
# Logs: <log folder>/ui-smoke.log, a failed run's kept as failed/<time>-<branch>-ui-smoke.log.
# Environment: DEVLOCK_TOKEN (the pool claim uses <token>-ui-smoke, so the gate never takes or
# releases a simulator its caller holds), WB_GATE_LOAD_MAX and WB_GATE_LOAD_WAIT_S as in
# wait-for-quiet.mts, WB_UI_TIMEOUT (seconds a class's run may take, default 600 here).
# Exit status: 0 passed, 1 failed, 2 usage.
set -euo pipefail
[ $# = 5 ] || { echo "usage: scripts/gate/ui-smoke-step.sh <worktree> <DerivedData> <Debug|Release> <log folder> <branch>" >&2; exit 2; }
tree=$1
derived=$2
config=$3
logs=$4
branch=$5
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
log="$logs/ui-smoke.log"
token="${DEVLOCK_TOKEN:-merge-gate}-ui-smoke"
case $config in
Debug) configure=() ;;
Release) configure=(--release) ;;
*) echo "ui-smoke-step.sh: the configuration is Debug or Release, not $config" >&2; exit 2 ;;
esac

cases=()
while IFS= read -r line; do
    line=${line%%#*}
    line=${line//[[:space:]]/}
    if [ -n "$line" ]; then cases+=("$line"); fi
done <"$tree/scripts/gate/ui-smoke.txt"
[ ${#cases[@]} -gt 0 ] || { echo "UI SMOKE FAILED: $tree/scripts/gate/ui-smoke.txt lists no case"; exit 1; }

sim=""
release_sim() {
    if [ -n "$sim" ]; then
        DEVLOCK_TOKEN=$token mise -C "$root" run sim -- release "$sim" >>"$log" 2>&1 \
            || echo "warning: could not release the simulator $sim" >&2
        sim=""
    fi
}
trap release_sim EXIT
kept() { "$here/keep-log.sh" "$log" "$branch"; }
# The assertions that failed in run log `$1`, one per line, without the source path before them.
assertions() { grep -E ': error: -\[BrowserUITests\.' "$1" | sed -E 's/^.*: error: -\[/-[/' | sort -u || true; }

# `<case> ...`: claims a simulator, runs those cases under watch-load.mts, releases it. Sets status
# (watch-load's exit status) and failed (the cases with no "passed" line).
run_cases() {
    : >"$log"
    if ! sim=$(DEVLOCK_TOKEN=$token mise -C "$root" run sim -- claim tv "merge gate: UI smoke of $branch" 2>>"$log"); then
        sim=""
        tail -5 "$log"
        echo "UI SMOKE FAILED: no simulator from the pool (log: $(kept))"
        exit 1
    fi
    started=$(date +%s)
    status=0
    WB_UI_TIMEOUT=${WB_UI_TIMEOUT:-600} bun "$here/watch-load.mts" -- "$tree/scripts/ui/only.sh" --sim "$sim" \
        --derived-data "$derived" ${configure[@]+"${configure[@]}"} "$@" >>"$log" 2>&1 || status=$?
    release_sim
    sed -n -E "s/^Test Case '-\[BrowserUITests\.([^ ]+) ([^]]+)\]' (passed|failed) \(([0-9.]+) seconds\)\.$/  \3  \1\/\2 (\4 s)/p" "$log"
    grep -E '^\[load\] (under|the load reached)' "$log" || true
    failed=()
    local name
    for name in "$@"; do
        if ! grep -qF "Test Case '-[BrowserUITests.${name%%/*} ${name#*/}]' passed" "$log"; then failed+=("$name"); fi
    done
    echo "UI smoke run took $(($(date +%s) - started)) s"
}

run_cases "${cases[@]}"
if [ "$status" = 0 ] && [ ${#failed[@]} = 0 ]; then exit 0; fi
case $status in
0)
    echo "UI SMOKE FAILED: these cases did not run: ${failed[*]} (renamed? scripts/gate/ui-smoke.txt names them; log: $(kept))"
    exit 1
    ;;
1)
    echo "UI SMOKE FAILED with the load under the limit throughout: ${failed[*]:-the run} (log: $(kept))"
    exit 1
    ;;
3) ;;
*)
    echo "UI SMOKE FAILED: watch-load.mts exited $status (log: $(kept))"
    exit 1
    ;;
esac

first=$(kept)
again=(${failed[@]+"${failed[@]}"})
[ ${#again[@]} -gt 0 ] || again=("${cases[@]}")
echo "UI smoke failed while the Mac was busy (log: $first): running ${again[*]} once more after a wait for a quiet Mac"
# Exit 1 only says the wait ran out; the run goes ahead, and watch-load.mts judges it.
bun "$here/wait-for-quiet.mts" || true
run_cases "${again[@]}"
if [ "$status" = 0 ] && [ ${#failed[@]} = 0 ]; then
    echo "UI smoke passed on the second run. Failed on the first, on a busy Mac: ${again[*]} (log: $first)"
    exit 0
fi
second=$(assertions "$log")
if [ "$status" = 3 ] && [ -n "$second" ] && [ -z "$(comm -13 <(assertions "$first") <(printf '%s\n' "$second"))" ]; then
    echo "UI SMOKE FAILED twice with the same assertions: the branch's, though the Mac was busy: ${failed[*]:-the run} (log: $(kept))"
    printf '%s\n' "$second" | cut -c1-300
    exit 1
fi
case $status in
3) echo "UI SMOKE FAILED twice, each time while the Mac was busy: not yet a verdict on the branch; run the gate again when the Mac is quieter (log: $(kept))" ;;
1) echo "UI SMOKE FAILED again, this time with the load under the limit throughout: ${failed[*]:-the run} (log: $(kept))" ;;
0) echo "UI SMOKE FAILED: these cases did not run the second time: ${failed[*]} (log: $(kept))" ;;
*) echo "UI SMOKE FAILED: watch-load.mts exited $status (log: $(kept))" ;;
esac
exit 1
