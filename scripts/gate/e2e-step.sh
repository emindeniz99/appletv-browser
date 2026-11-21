#!/bin/bash
# The merge gate's e2e step (scripts/merge-gate.sh --e2e): the phone remote's quick tier,
# `mise run e2e:quick`, in a simulator of its own, judged by the load it ran under.
#   scripts/gate/e2e-step.sh <merged worktree> <Browser.app> <log folder> <branch>
# Each run gets a new simulator, slim (scripts/sim/slim-tv.json) and deleted afterwards. Before a
# run, wait-for-quiet.mts waits (at most 15 minutes) for the one-minute load average to fall under the limit; during it, watch-load.mts
# follows the load. A failure with the load under the limit at every look is the branch's: the step
# stops. A failure while the load reached the limit may be the load's: on 2026-11-21 the load rose
# from 19.99 to 247 during the checks, one failed, and the same gate run again at once passed
# (docs/bugs/2026-11-21-e2e-load-rises-during-run.md). So the step keeps that log and runs the
# checks once more, on a new simulator, after another wait. A second failure on a busy Mac stops the
# step and says that neither run is a verdict on the branch. A pass counts on any Mac.
# Logs: <log folder>/e2e.log, a failed run's kept as failed/<time>-<branch>-e2e.log (keep-log.sh).
# Environment: WB_GATE_LOAD_MAX and WB_GATE_LOAD_WAIT_S, as in wait-for-quiet.mts.
# Exit status: 0 passed, 1 failed, 2 usage.
set -euo pipefail
[ $# = 4 ] || { echo "usage: scripts/gate/e2e-step.sh <worktree> <Browser.app> <log folder> <branch>" >&2; exit 2; }
tree=$1
app=$2
logs=$3
branch=$4
here=$(cd "$(dirname "$0")" && pwd)

sim=""
drop_sim() {
    if [ -n "$sim" ]; then
        xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true
        xcrun simctl delete "$sim" || echo "warning: could not delete the simulator $sim" >&2
        sim=""
    fi
}
trap drop_sim EXIT
kept() { "$here/keep-log.sh" "$logs/e2e.log" "$branch"; }
# Every simulator made on this Mac runs slim (docs/testing.md#slim-simulators), as the pool's do
# (scripts/sim/pool.mts), with the same profile: it goes on before the first boot, so that boot
# already starts none of the services the checks never use, and the simulator loads the Mac less.
# Without simslim, or if it fails, the simulator runs stock: the gate must not stop over memory.
slim() {
    if ! simslim --version >/dev/null 2>&1; then
        echo "simslim is not installed: the simulator runs stock (docs/testing.md#slim-simulators)"
        return
    fi
    local out
    if ! out=$(simslim on "$1" --profile "$here/../sim/slim-tv.json" --preserve-boot-state 2>&1); then
        echo "simslim on failed, the simulator runs stock: $out"
    fi
}

for run in 1 2; do
    drop_sim
    sim=$(xcrun simctl create "MergeGate-e2e" "Apple TV 4K (2nd generation)" com.apple.CoreSimulator.SimRuntime.tvOS-27-2)
    slim "$sim"
    xcrun simctl boot "$sim"
    xcrun simctl bootstatus "$sim" -b >/dev/null
    xcrun simctl install "$sim" "$app"
    # Exit 1 only says the wait ran out; the run goes ahead, and the watch below judges it.
    bun "$here/wait-for-quiet.mts" || true
    status=0
    bun "$here/watch-load.mts" -- mise -C "$tree" run e2e:quick -- --sim "$sim" >"$logs/e2e.log" 2>&1 || status=$?
    grep -E '^FAIL|checks passed|^\[load\]' "$logs/e2e.log" || true
    case $status in
    0) exit 0 ;;
    3)
        if [ "$run" = 1 ]; then
            echo "e2e failed while the Mac was busy (log: $(kept)): running it once more, on a new simulator"
        else
            echo "E2E FAILED twice, each time while the Mac was busy: not yet a verdict on the branch; run the gate again when the Mac is quieter (log: $(kept))"
            exit 1
        fi
        ;;
    1)
        echo "E2E FAILED with the load under the limit throughout (log: $(kept))"
        exit 1
        ;;
    *)
        echo "E2E FAILED: watch-load.mts exited $status (log: $(kept))"
        exit 1
        ;;
    esac
done
