#!/bin/bash
# The milestone check (docs/testing.md#the-milestone-check): everything the repository can test
# without the Apple TV, for the end of a batch of work and before the repository goes public. Not
# for every branch: the merge gate covers that.
#   DEVLOCK_TOKEN=<your task> mise run full-check
# Steps, each under its lock, all run even after one fails; a summary at the end, non-zero exit
# when any failed:
#   1. mise run lint
#   2. every BrowserCore package test (mise run test)
#   3. a Release build of the app and the UI tests for a pool simulator, then the UI test classes
#      FocusTransitions, PlayerAndSignIn and ProfileTests (scripts/ui/only.sh --release)
#   4. the phone remote's full suites, e2e and e2e-secure, on that build
# The simulator comes from the pool (mise run sim) and is released at the end. The monkey test and
# RemotePresses (the Apple TV's presses) are not part of it. Logs: $WB_WORK_ROOT/full-check/.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=${WB_WORK_ROOT:-$root/build}
logs="$work/full-check/$(basename "$root")"
derived="$work/DerivedData/$(basename "$root")"
: "${DEVLOCK_TOKEN:?Set DEVLOCK_TOKEN to a name for your task (the simulator pool needs it)}"
mkdir -p "$logs"
cd "$root" || exit 1

summary=()
failed=0
step() {
    local name=$1 log="$logs/$1.log" started
    shift
    started=$(date +%s)
    if "$@" >"$log" 2>&1; then
        summary+=("ok      $name ($(($(date +%s) - started)) s)")
    else
        summary+=("FAILED  $name ($(($(date +%s) - started)) s, log: $log)")
        failed=1
    fi
}

step lint mise run lint
step package-tests mise run test

sim=$(mise run sim -- claim tv "full-check ($(basename "$root"))") || { echo "no simulator from the pool" >&2; exit 1; }
trap 'mise run sim -- release "$sim"' EXIT
# FocusTransitions alone took 1720 s on 2026-11-14 and the three classes 2,100 s, past ui:only's
# default 1800 s, which stopped the run in PlayerAndSignIn.
WB_UI_TIMEOUT=3600 step ui-tests scripts/ui/only.sh --sim "$sim" --build --release FocusTransitions PlayerAndSignIn ProfileTests
app="$derived/Build/Products/Release-appletvsimulator/Browser.app"
# A fresh install for the e2e suites, as in their own runs: ProfileTests leaves its test profiles
# in the app.
xcrun simctl uninstall "$sim" "$("$root/scripts/bundle-id.sh")" >/dev/null 2>&1 || true
if [ -d "$app" ] && xcrun simctl install "$sim" "$app"; then
    step e2e mise run e2e -- --sim "$sim"
    step e2e-secure mise run e2e-secure -- --sim "$sim"
else
    summary+=("FAILED  e2e and e2e-secure: no Release build to install ($app)")
    failed=1
fi

printf '%s\n' "${summary[@]}"
exit $failed
