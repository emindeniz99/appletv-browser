#!/bin/bash
# Only the named UI test classes or tests, in your simulator (docs/testing.md#iterating-on-a-change):
#   mise run ui:only -- --sim <udid> [--build] [--release] [--derived-data <dir>] <Class>[/<test>] ...
# The first run in a checkout, and every run with --build, builds the app and the UI tests for that
# one simulator (Debug unless --release) through scripts/xcodebuild.sh under the xcode-build lock,
# into $WB_WORK_ROOT/DerivedData/<checkout folder>, or <dir> with --derived-data (the merge gate's
# --ui-smoke runs on the gate's own UI test build that way). Other runs only run the tests
# (test-without-building, under the native-tests lock): pass --build after changing the app or
# the tests. The script starts this checkout's test server on a free port for the run, passes it
# as TEST_RUNNER_WB_SERVER, and stops it afterwards (unless TEST_RUNNER_WB_SERVER is already set).
# TEST_RUNNER_* variables reach the tests as usual.
#
# Each class starts on a fresh install: before it, the script uninstalls the app with its data,
# resets the simulator's keychain and privacy grants (as a pool claim does) and installs the build
# again, then runs that class's tests in one xcodebuild run. A class that failed halfway can leave
# state behind (a PIN-locked profile once made the next two classes fail in full, 36 false
# failures: docs/bugs/2026-11-15-ui-failed-pin-test-locks-later-classes.md). Every class runs even
# after one failed; the exit status is non-zero when any did. --keep-install runs everything in one
# xcodebuild run on the installed app, as before. A minute for each test of the class, at least
# 1800 s, bounds a class's run (scripts/ui/classes.py); WB_UI_TIMEOUT (seconds) sets another bound.
# A run it ends fails and says so: the tests after that never ran.
# xcodebuild also ends with 0 when a test skipped itself or none ran. So each run's output is read
# again (scripts/ui/results.py), and the summary names what was left out: a skipped test with its reason,
# and a declared or named one that never ran. Both fail the run, but for the skips in
# scripts/ui/known-skips.txt.
# --build with no class only builds, for runs in several simulators after it (full-check.sh).
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=${WB_WORK_ROOT:-$root/build}
derived="$work/DerivedData/$(basename "$root")"
usage="usage: mise run ui:only -- --sim <udid> [--build] [--release] [--keep-install] [--derived-data <dir>] <Class>[/<test>] ..."

sim=""
build=0
fresh=1
config=Debug
classes=()
only=()
while [ $# -gt 0 ]; do
    case "$1" in
    --sim) sim=$2; shift ;;
    --build) build=1 ;;
    --release) config=Release ;;
    --keep-install) fresh=0 ;;
    --derived-data) derived=$2; shift ;;
    -*) echo "unknown option: $1" >&2; echo "$usage" >&2; exit 2 ;;
    *)
        only+=("$1")
        class=${1%%/*}
        case " ${classes[*]-} " in *" $class "*) ;; *) classes+=("$class") ;; esac
        ;;
    esac
    shift
done
if [ -z "$sim" ] || { [ ${#only[@]} = 0 ] && [ "$build" = 0 ]; }; then echo "$usage" >&2; exit 2; fi
destination="platform=tvOS Simulator,id=$sim"
xcode=(-project "$root/Browser.xcodeproj" -scheme Browser -configuration "$config" -destination "$destination"
    -derivedDataPath "$derived")

if [ "$build" = 1 ] || [ ! -d "$derived/Build/Products/$config-appletvsimulator/BrowserUITests-Runner.app" ]; then
    "$root/scripts/lock.sh" run xcode-build "ui:only build-for-testing ($(basename "$root"))" 1800 -- env WB_WORK_ROOT="$work" \
        "$root/scripts/xcodebuild.sh" "${xcode[@]}" build-for-testing -quiet
fi
[ ${#only[@]} -gt 0 ] || exit 0

server=""
output=$(mktemp "${TMPDIR:-/tmp}/ui-only.XXXXXX")
cleanup() {
    if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; fi
    rm -f "$output"
}
trap cleanup EXIT

# This checkout's own test server, on a free port and the one after it (HTTPS), so a run never
# reuses another worktree's server, which lacks this branch's new pages (2026-11-09). A
# TEST_RUNNER_WB_SERVER set by the caller is used as it is. The server also reads this simulator's
# Now Playing (--now-playing-sim), which a test cannot read from inside the simulator.
# The port is free when picked, but another run can pick it too before either server binds: on
# 2026-12-17 two runs started together got 8300, the second server could not bind and exited, the
# check below got its answer from the first run's server, and that run's tests then reset the
# other run's reports and lost their server when it ended. So the port must be our own server's
# (lsof) before it counts; if that server exited, the next free pair is tried.
if [ -z "${TEST_RUNNER_WB_SERVER:-}" ]; then
    from=8300
    port=""
    while [ -z "$port" ]; do
        port=$(/usr/bin/python3 -I -c '
import socket, sys
for port in range(int(sys.argv[1]), 8400, 2):
    try:
        with socket.socket() as a, socket.socket() as b:
            a.bind(("0.0.0.0", port)); b.bind(("0.0.0.0", port + 1))
        print(port); break
    except OSError:
        pass' "$from")
        [ -n "$port" ] || { echo "no free port pair in 8300-8399 for the test server" >&2; exit 1; }
        /usr/bin/python3 -I "$root/scripts/test-server.py" --port "$port" --now-playing-sim "$sim" \
            >"$work/ui-only-test-server-$port.log" 2>&1 &
        server=$!
        # The first start renders the test video, which takes a while.
        for _ in $(seq 120); do
            kill -0 "$server" 2>/dev/null || break
            if lsof -nP -a -p "$server" -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1 \
                && curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$port/"; then break; fi
            sleep 1
        done
        if ! kill -0 "$server" 2>/dev/null; then
            echo "the test server on $port exited (another run took the port?); trying the next pair" >&2
            from=$((port + 2))
            port=""
        fi
    done
    export TEST_RUNNER_WB_SERVER="http://127.0.0.1:$port"
    echo "test server: $TEST_RUNNER_WB_SERVER (this checkout)"
fi

# This simulator's own phone-remote ports (scripts/sim/ports.mts): the tests launch the app on them
# and connect there, so an app in another simulator cannot answer for this one.
TEST_RUNNER_WB_REMOTE_PORT_BASE=$(bun "$root/scripts/sim/ports.mts" "$sim")
export TEST_RUNNER_WB_REMOTE_PORT_BASE

# `<class>`: the most seconds its run may take.
limit_for() {
    local tests
    if [ -n "${WB_UI_TIMEOUT:-}" ]; then echo "$WB_UI_TIMEOUT"; return; fi
    tests=$(/usr/bin/python3 -I "$root/scripts/ui/classes.py" count "$1") || return 1
    echo $((tests * 60 > 1800 ? tests * 60 : 1800))
}
# `<names>`: runs those tests in one xcodebuild run of at most $limit seconds, under the
# native-tests lock. Sets status (xcodebuild's), left (a line for each test left out) and
# complete (0 when one of them had to run).
run_tests() {
    local args=() name
    for name in "$@"; do args+=("-only-testing:BrowserUITests/$name"); done
    status=0
    "$root/scripts/lock.sh" run native-tests "ui:only $* ($(basename "$root"))" "$limit" -- \
        timeout "$limit" xcodebuild "${xcode[@]}" test-without-building "${args[@]}" 2>&1 | tee "$output" \
        || status=$?
    complete=1
    left=$(/usr/bin/python3 -I "$root/scripts/ui/results.py" ui "$output" "$@") || complete=0
}

if [ "$fresh" = 0 ]; then
    limit=0
    for class in "${classes[@]}"; do limit=$((limit + $(limit_for "$class"))); done
    run_tests "${only[@]}"
    if [ -n "$left" ]; then printf '%s\n' "$left"; fi
    if [ "$status" = 0 ] && [ "$complete" = 0 ]; then status=1; fi
    exit "$status"
fi

app="$derived/Build/Products/$config-appletvsimulator/Browser.app"
bundle=$("$root/scripts/bundle-id.sh")
summary=()
failed=0
for class in "${classes[@]}"; do
    names=()
    for name in "${only[@]}"; do
        if [ "${name%%/*}" = "$class" ]; then names+=("$name"); fi
    done
    echo "== $class: a fresh install"
    xcrun simctl terminate "$sim" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl uninstall "$sim" "$bundle"
    xcrun simctl keychain "$sim" reset
    xcrun simctl privacy "$sim" reset all
    xcrun simctl install "$sim" "$app"
    limit=$(limit_for "$class")
    started=$(date +%s)
    run_tests "${names[@]}"
    if [ "$status" = 0 ] && [ "$complete" = 0 ]; then
        summary+=("FAILED  $class (tests left out, below; $(($(date +%s) - started)) s)")
        failed=1
    elif [ "$status" = 0 ]; then
        summary+=("ok      $class ($(($(date +%s) - started)) s)")
    elif [ "$status" = 124 ]; then
        summary+=("FAILED  $class (ended by its limit of $limit s: the tests after that never ran)")
        failed=1
    else
        summary+=("FAILED  $class ($(($(date +%s) - started)) s)")
        failed=1
    fi
    if [ -n "$left" ]; then summary+=("$left"); fi
done
if [ ${#summary[@]} -gt 1 ]; then printf '%s\n' "${summary[@]}"; fi
exit $failed
