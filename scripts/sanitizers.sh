#!/bin/bash
# Runs the app under a sanitizer in a tvOS simulator, with Main Thread Checker and Swift's
# executor checks on, and the package tests under the same sanitizer on the Mac
# (docs/testing.md#sanitizers).
#
#   scripts/sanitizers.sh <sim-udid> [thread|address|undefined] [seconds]
#
# 1. Builds the app and the UI tests (Debug, so Swift's own debug checks stay in) with the
#    sanitizer into $WB_DERIVED_DATA/<sanitizer> and installs the app.
# 2. Runs the monkey test for <seconds> (default 300) through scripts/monkey/run.mts, which
#    launches the app with the checks' environment and collects its stderr.
# 3. Runs FocusTransitions against the same build, with the same environment.
# 4. Runs the BrowserCore package tests with `swift test --sanitize=<sanitizer>`.
#
# Reports go to build/sanitizers/<sanitizer>-<time>/: the monkey's summary.json lists each
# sanitizer report once, by the first frame in the app's code. Simulator only.
# Environment: WB_DERIVED_DATA (default build/DerivedData/sanitizers), WB_SCRATCH (swift test's
# scratch path, default build/swiftpm-sanitizers), WB_PORT (test server, default 8200).
# On a Mac shared with other agents, devlock (when installed) holds xcode-build for the build and
# native-tests for each test run, and kills what a run leaves behind.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
bundle=$("$root/scripts/bundle-id.sh")
udid=${1:?usage: scripts/sanitizers.sh <sim-udid> [thread|address|undefined] [seconds]}
sanitizer=${2:-thread}
seconds=${3:-300}
case "$sanitizer" in
thread) flag=-enableThreadSanitizer ;;
address) flag=-enableAddressSanitizer ;;
undefined) flag=-enableUndefinedBehaviorSanitizer ;;
*) echo "unknown sanitizer: $sanitizer" >&2; exit 2 ;;
esac
derived=${WB_DERIVED_DATA:-$root/build/DerivedData/sanitizers}/$sanitizer
scratch=${WB_SCRATCH:-$root/build/swiftpm-sanitizers}/$sanitizer
port=${WB_PORT:-8200}
out=$root/build/sanitizers/$sanitizer-$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "$out"

# lock <name> <reason> <ttl> -- <command>: under devlock when it is installed.
lock() {
    local name=$1 reason=$2 ttl=$3
    shift 4
    if command -v devlock >/dev/null; then
        devlock run "$name" "$reason" "$ttl" -- timeout "$ttl" "$@"
    else
        "$@"
    fi
}

echo "== build ($sanitizer) into $derived"
lock xcode-build "sanitizers: $sanitizer build" 2400 -- \
    xcodebuild build-for-testing -project "$root/Browser.xcodeproj" -scheme Browser -configuration Debug \
    -destination "platform=tvOS Simulator,id=$udid" -derivedDataPath "$derived" "$flag" YES \
    >"$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
xcrun simctl install "$udid" "$derived/Build/Products/Debug-appletvsimulator/Browser.app"

echo "== monkey, $seconds s"
status=0
lock native-tests "sanitizers: $sanitizer monkey" $((seconds + 600)) -- \
    mise -C "$root" exec -- bun "$root/scripts/monkey/run.mts" --sim "$udid" --derived-data "$derived" --seconds "$seconds" \
    --port "$port" --hang 30 --out "$out/monkey" || status=1

echo "== FocusTransitions"
# The same checks as the monkey's launch; FocusTransitions passes TEST_RUNNER_WB_APP_ENV on to the
# app it launches. Its stderr is not captured there, so Thread Sanitizer writes to a file.
app_env="TSAN_OPTIONS=halt_on_error=0:log_path=$out/focus-tsan"
app_env+=" DYLD_INSERT_LIBRARIES=/usr/lib/libMainThreadChecker.dylib MTC_RESET_INSERT_LIBRARIES=1 MTC_CRASH_ON_REPORT=1"
app_env+=" SWIFT_IS_CURRENT_EXECUTOR_LEGACY_MODE_OVERRIDE=isIsolatingCurrentContext SWIFT_UNEXPECTED_EXECUTOR_LOG_LEVEL=2"
app_env+=" SWIFT_DEBUG_VALIDATE_UNCHECKED_CONTINUATIONS=1"
curl -s -o /dev/null "http://127.0.0.1:$port/find" || {
    /usr/bin/python3 "$root/scripts/test-server.py" --port "$port" >"$out/server.log" 2>&1 &
    server=$!
    trap 'kill $server 2>/dev/null' EXIT
    sleep 5
}
xctestrun=$(ls -t "$derived"/Build/Products/*.xctestrun | head -1)
# A fresh install: the monkey leaves per-site choices behind (Dark Pages on for the test server's
# host failed testThisSiteChoicesAndReset), and FocusTransitions expects the defaults.
xcrun simctl uninstall "$udid" "$bundle"
xcrun simctl install "$udid" "$derived/Build/Products/Debug-appletvsimulator/Browser.app"
TEST_RUNNER_WB_SERVER="http://127.0.0.1:$port" TEST_RUNNER_WB_APP_ENV="$app_env" \
    lock native-tests "sanitizers: $sanitizer FocusTransitions" 1200 -- \
    xcodebuild test-without-building -xctestrun "$xctestrun" -destination "id=$udid" \
    -only-testing:BrowserUITests/FocusTransitions -resultBundlePath "$out/focus.xcresult" \
    >"$out/focus.log" 2>&1 || status=1
grep -E "Executed [0-9]+ tests|error: -\[" "$out/focus.log" | tail -20 || true
xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true

if [ "$sanitizer" != undefined ]; then
    echo "== BrowserCore tests"
    skip=()
    # deepRecursion builds a 30,000-level trie on LargeStack's 64 MB thread, about 2 KB a level.
    # Address Sanitizer's frames are larger, so it overflows there and nowhere else (2026-11-07).
    [ "$sanitizer" = address ] && skip=(--skip deepRecursion)
    lock native-tests "sanitizers: $sanitizer package tests" 1500 -- \
        swift test --package-path "$root/Packages/BrowserCore" --scratch-path "$scratch" --sanitize="$sanitizer" \
        ${skip[@]+"${skip[@]}"} >"$out/package.log" 2>&1 || status=1
    grep -E "Test run with|Executed .* tests|ThreadSanitizer|AddressSanitizer|Fatal error" "$out/package.log" | tail -10 || true
fi

found=$(cat "$out"/focus-tsan.* 2>/dev/null | grep -c "WARNING: ThreadSanitizer" || true)
echo "FocusTransitions Thread Sanitizer reports: $found (in $out/focus-tsan.*)"
echo "Monkey summary: $out/monkey/summary.json"
exit $status
