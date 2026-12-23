#!/bin/bash
# The milestone check (docs/testing.md#the-milestone-check): everything the repository can test
# without the Apple TV, for the end of a batch of work and before the repository goes public. Not
# for every branch: the merge gate covers that.
#   DEVLOCK_TOKEN=<your task> mise run full-check
# Steps, each under its lock, all run even after one fails; a summary at the end, non-zero exit
# when any failed:
#   1. mise run lint
#   2. every BrowserCore package test (mise run test)
#   3. the distribution build and its binary check (mise run lint:distribution)
#   4. a Release build of the app and the UI tests, then every UI test class but Monkey,
#      RemotePresses and ReadmeScreenshots, each on a fresh install (scripts/ui/only.sh
#      --release), half of them in each of two pool simulators at the same time (one after the
#      other, they took 3 h 40 min on 2026-12-23); the classes are read from BrowserUITests/
#      (scripts/ui/classes.py), so a new class joins the check by itself
#   5. the phone remote's full suites, e2e and e2e-secure, on that build
# WB_UI_SIMS=1 runs step 4 in one simulator, for a Mac short of memory.
# The simulators come from the pool (mise run sim) and are released at the end. The monkey test,
# RemotePresses (the Apple TV's presses) and ReadmeScreenshots (mise run screenshots) are not part
# of it. Logs: $WB_WORK_ROOT/full-check/<checkout folder>/<step>.log, written again by every run; a
# failed step's log is also kept as failed/<time>-<commit>-<step>.log there (scripts/gate/keep-log.sh).
# Under the UI and package tests' lines the summary names each test left out: one that skipped itself,
# with its reason, and one that never ran. Both fail the step, but for the skips listed in
# scripts/ui/known-skips.txt (scripts/ui/results.py).
# A pass is recorded for the merge gate only when the checkout held nothing but its commit, before and
# after (scripts/gate/full-check-passed.sh).
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=${WB_WORK_ROOT:-$root/build}
logs="$work/full-check/$(basename "$root")"
derived="$work/DerivedData/$(basename "$root")"
: "${DEVLOCK_TOKEN:?Set DEVLOCK_TOKEN to a name for your task (the simulator pool needs it)}"
mkdir -p "$logs"
cd "$root" || exit 1
# A new worktree lacks the block lists and PDF.js, which git ignores; without them every build
# step fails after lint and the package tests have run (2026-11-15).
scripts/worktree-inputs.sh "$root" || { echo "full-check: this checkout cannot build (above)" >&2; exit 1; }

checked=$(git rev-parse HEAD)
unknown=$(scripts/gate/full-check-passed.sh unknown)
if [ -n "$unknown" ]; then
    printf 'This check will not be recorded for a release: the checkout has files its commit does not:\n%s\n' "$unknown"
fi
summary=()
failed=0
step() {
    local name=$1 log="$logs/$1.log" started kept line
    shift
    started=$(date +%s)
    if "$@" >"$log" 2>&1; then
        summary+=("ok      $name ($(($(date +%s) - started)) s)")
    else
        # The next run writes the same file: keep this one under its own name.
        kept=$(scripts/gate/keep-log.sh "$log" "$(git rev-parse --short HEAD)")
        summary+=("FAILED  $name ($(($(date +%s) - started)) s, log: $kept)")
        failed=1
    fi
    # What the step's tests left out (scripts/ui/results.py).
    while IFS= read -r line; do summary+=("        $line"); done \
        < <(grep -E '^(skipped|SKIPPED|NOT RUN|UNKNOWN)  ' "$log")
}
package_tests() {
    mise run test || return 1
    /usr/bin/python3 -I scripts/ui/results.py package "$logs/package-tests.log"
}

step lint mise run lint
step package-tests package_tests
step distribution mise run lint:distribution

parts=${WB_UI_SIMS:-2}
sims=()
release_sims() {
    local i
    for i in "${!sims[@]}"; do DEVLOCK_TOKEN="$(token "$i")" mise run sim -- release "${sims[$i]}"; done
}
# A claim with the same token returns the same simulator, so each part has a token of its own.
token() { if [ "$1" = 0 ]; then echo "$DEVLOCK_TOKEN"; else echo "$DEVLOCK_TOKEN-$1"; fi; }
trap release_sims EXIT
for ((i = 0; i < parts; i++)); do
    udid=$(DEVLOCK_TOKEN="$(token "$i")" mise run sim -- claim tv "full-check ($(basename "$root"))") \
        || { echo "no simulator from the pool" >&2; exit 1; }
    sims+=("$udid")
done
sim=${sims[0]}

# One build, then a part of the classes in each simulator, each with its own log
# (ui-tests-<part>.log, from 1); the step's log holds them all.
ui_tests() {
    local i failed=0 classes runs=()
    scripts/ui/only.sh --sim "$sim" --build --release || return 1
    for ((i = 0; i < parts; i++)); do
        classes=$(/usr/bin/python3 -I scripts/ui/classes.py share "$parts" "$i") || return 1
        # shellcheck disable=SC2086 # one class a word
        DEVLOCK_TOKEN="$(token "$i")" scripts/ui/only.sh --sim "${sims[$i]}" --release $classes \
            >"$logs/ui-tests-$((i + 1)).log" 2>&1 &
        runs+=($!)
    done
    for i in "${!runs[@]}"; do wait "${runs[$i]}" || failed=1; done
    for i in "${!runs[@]}"; do cat "$logs/ui-tests-$((i + 1)).log"; done
    return $failed
}
rm -f "$logs"/ui-tests-*.log
step ui-tests ui_tests
app="$derived/Build/Products/Release-appletvsimulator/Browser.app"
# A fresh install for the e2e suites, as in their own runs: the last UI class leaves its state in
# the app.
xcrun simctl uninstall "$sim" "$("$root/scripts/bundle-id.sh")" >/dev/null 2>&1 || true
if [ -d "$app" ] && xcrun simctl install "$sim" "$app"; then
    step e2e mise run e2e -- --sim "$sim"
    step e2e-secure mise run e2e-secure -- --sim "$sim"
else
    summary+=("FAILED  e2e and e2e-secure: no Release build to install ($app)")
    failed=1
fi

printf '%s\n' "${summary[@]}"
if [ "$failed" = 0 ]; then
    if [ -n "$unknown" ]; then
        printf 'not recorded for a release: when the check began, the checkout had files its commit does not:\n%s\n' "$unknown"
    else
        scripts/gate/full-check-passed.sh record "$checked" 2>&1
    fi
fi
exit $failed
