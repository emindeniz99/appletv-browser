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
#   4. a Release build of the app and the UI tests for a pool simulator, then every UI test class
#      but Monkey, RemotePresses and ReadmeScreenshots, each on a fresh install
#      (scripts/ui/only.sh --release); the classes are read from BrowserUITests/, so a new class
#      joins the check by itself
#   5. the phone remote's full suites, e2e and e2e-secure, on that build
# The simulator comes from the pool (mise run sim) and is released at the end. The monkey test,
# RemotePresses (the Apple TV's presses) and ReadmeScreenshots (mise run screenshots) are not part
# of it. Logs: $WB_WORK_ROOT/full-check/<checkout folder>/<step>.log, written again by every run; a
# failed step's log is also kept as failed/<time>-<commit>-<step>.log there (scripts/gate/keep-log.sh).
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

# What passed is a commit: recorded for the merge gate only when nothing else was in the files.
checked=$(git rev-parse HEAD)
clean=$(git status --porcelain --untracked-files=no)
summary=()
failed=0
step() {
    local name=$1 log="$logs/$1.log" started kept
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
}

step lint mise run lint
step package-tests mise run test
step distribution mise run lint:distribution

sim=$(mise run sim -- claim tv "full-check ($(basename "$root"))") || { echo "no simulator from the pool" >&2; exit 1; }
trap 'mise run sim -- release "$sim"' EXIT
# Every class that declares itself an XCTestCase, but the monkey (a long random run of its own) and
# RemotePresses (presses on the Apple TV), and ReadmeScreenshots, which checks nothing and only
# makes the README's pictures (mise run screenshots). Until 2026-11-15 the list was typed here and held three
# classes; StorageSurvivalTests, left out, had a failure only a hand-run found
# (docs/bugs/2026-11-15-ui-failed-pin-test-locks-later-classes.md).
classes=()
while IFS= read -r class; do
    case "$class" in Monkey | RemotePresses | ReadmeScreenshots) ;; *) classes+=("$class") ;; esac
done < <(sed -n -E 's/^.*final class ([A-Za-z0-9_]+): XCTestCase.*$/\1/p' "$root"/BrowserUITests/*.swift | sort)
# WB_UI_TIMEOUT bounds each class's run (ui:only runs one class at a time): FocusTransitions alone
# took about 1700 s on 2026-11-15.
WB_UI_TIMEOUT=2700 step ui-tests scripts/ui/only.sh --sim "$sim" --build --release "${classes[@]}"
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
    if [ -z "$clean$(git status --porcelain --untracked-files=no)" ] && [ "$(git rev-parse HEAD)" = "$checked" ]; then
        scripts/gate/full-check-passed.sh record
    else
        echo "not recorded for a release: the checkout had changes that are not committed, or its commit changed"
    fi
fi
exit $failed
