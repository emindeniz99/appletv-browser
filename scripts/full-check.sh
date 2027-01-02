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
#   4. a Release build of the app and the UI tests, then on that build, in three pool simulators at
#      the same time, every UI test class but Monkey, RemotePresses and ReadmeScreenshots, each on a
#      fresh install (scripts/ui/only.sh --release), and the phone remote's full suites, e2e and
#      e2e-secure. They are jobs, the longest first, and a simulator that is done with one takes the
#      next; the classes are read from BrowserUITests/ (scripts/ui/classes.py), so a new class joins
#      the check by itself
# WB_UI_SIMS=<n> runs step 4 in n simulators: 2 or 1 for a Mac short of memory.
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
# `<name> <command>…`: runs it with its output in the step's log, and keeps its status and seconds for
# `report`, which a simulator's own shell could not put into the summary.
run() {
    local name=$1 started status=0
    shift
    started=$(date +%s)
    "$@" >"$logs/$name.log" 2>&1 </dev/null || status=$?
    echo "$status $(($(date +%s) - started))" >"$logs/$name.status"
}
report() {
    local name=$1 log="$logs/$1.log" status seconds kept line
    if ! read -r status seconds <"$logs/$name.status"; then
        summary+=("FAILED  $name (never ran)")
        failed=1
        return
    fi 2>/dev/null
    if [ "$status" = 0 ]; then
        summary+=("ok      $name ($seconds s)")
    else
        # The next run writes the same file: keep this one under its own name.
        kept=$(scripts/gate/keep-log.sh "$log" "$(git rev-parse --short HEAD)")
        summary+=("FAILED  $name ($seconds s, log: $kept)")
        failed=1
    fi
    # What the step's tests left out (scripts/ui/results.py), each once: a job's log and the whole
    # step's own count both name it.
    while IFS= read -r line; do summary+=("        $line"); done \
        < <(grep -E '^(skipped|SKIPPED|NOT RUN|UNKNOWN)  ' "$log" | awk '!seen[$0]++')
}
step() {
    run "$@"
    report "$1"
}
package_tests() {
    mise run test || return 1
    /usr/bin/python3 -I scripts/ui/results.py package "$logs/package-tests.log"
}

step lint mise run lint
step package-tests package_tests
step distribution mise run lint:distribution

parts=${WB_UI_SIMS:-3}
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

app="$derived/Build/Products/Release-appletvsimulator/Browser.app"
# `<udid>`: the phone remote's suites, each on a fresh install, as in their own runs: the last job
# leaves its state in the app.
remote_suites() {
    local name
    for name in e2e e2e-secure; do
        xcrun simctl uninstall "$1" "$("$root/scripts/bundle-id.sh")" >/dev/null 2>&1 || true
        xcrun simctl install "$1" "$app" && run "$name" mise run "$name" -- --sim "$1"
    done
}
# `<i>`: simulator i's part of the work: the next job nobody has taken, until none is left. Job n's log is
# ui-tests-<n>.log, and its status is written only when it ended.
work_through() {
    local i=$1 n=0 job status
    while IFS= read -r job; do
        n=$((n + 1))
        mkdir "$jobs/$n" 2>/dev/null || continue
        if [ "$job" = remote ]; then
            remote_suites "${sims[$i]}"
            continue
        fi
        status=0
        # shellcheck disable=SC2086 # one class or test a word
        DEVLOCK_TOKEN="$(token "$i")" scripts/ui/only.sh --sim "${sims[$i]}" --release $job \
            >"$logs/ui-tests-$n.log" 2>&1 </dev/null || status=1
        echo "$status" >"$jobs/$n/status"
    done <"$jobs/list"
}
# One build, then the jobs; the step's log holds them all. A test counts once: in the whole of it every
# declared test must have run, whatever became of the jobs.
ui_tests() {
    local i n count classes failed=0 runs=()
    scripts/ui/only.sh --sim "$sim" --build --release || return 1
    # The remote's suites take about 8 minutes, so they go with the long jobs, second.
    /usr/bin/python3 -I scripts/ui/classes.py jobs | awk 'NR == 2 { print "remote" } { print }' >"$jobs/list"
    count=$(wc -l <"$jobs/list")
    for ((i = 0; i < parts; i++)); do
        work_through "$i" &
        runs+=($!)
    done
    wait "${runs[@]}"
    for ((n = 1; n <= count; n++)); do
        if [ "$(sed -n "${n}p" "$jobs/list")" = remote ]; then continue; fi
        cat "$logs/ui-tests-$n.log"
        if [ "$(cat "$jobs/$n/status")" != 0 ]; then
            echo "FAILED  job $n: ui-tests-$n.log"
            failed=1
        fi
    done >"$jobs/log"
    cat "$jobs/log"
    classes=$(/usr/bin/python3 -I scripts/ui/classes.py names) || return 1
    # shellcheck disable=SC2086 # one class a word
    /usr/bin/python3 -I scripts/ui/results.py ui "$jobs/log" $classes || failed=1
    return $failed
}
jobs=$(mktemp -d "${TMPDIR:-/tmp}/full-check.XXXXXX")
rm -f "$logs"/ui-tests-*.log "$logs"/e2e*.status
step ui-tests ui_tests
report e2e
report e2e-secure
rm -rf "$jobs"

printf '%s\n' "${summary[@]}"
if [ "$failed" = 0 ]; then
    if [ -n "$unknown" ]; then
        printf 'not recorded for a release: when the check began, the checkout had files its commit does not:\n%s\n' "$unknown"
    else
        scripts/gate/full-check-passed.sh record "$checked" 2>&1
    fi
fi
exit $failed
