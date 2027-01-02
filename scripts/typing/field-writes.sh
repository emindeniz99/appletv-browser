#!/bin/bash
# Types into the search screen in a simulator and reports every write the app makes to the field
# while the text goes in. There must be none: a write while the user types is what lost characters
# from the iPhone's Apple TV keyboard (docs/bugs/2026-11-07-iphone-typing-loses-characters.md). The
# keyboard there edits the field through a remote text session, and each write sent an older text
# back to the phone. XCUITest's own typing cannot show that loss, because a local keyboard edits in
# step with the app; the writes themselves are what this counts, with a breakpoint on -[UITextField
# setText:] and -[UISearchBar setText:].
#
# Usage: scripts/typing/field-writes.sh <sim-udid> <derived-data> [text]
# Needs the Release build and the UI test runner in <derived-data> (xcodebuild build-for-testing,
# docs/testing.md), installed in the simulator. Exits 1 if anything wrote to the field.

set -euo pipefail

SIM="${1:?simulator UDID}"
DERIVED="${2:?derived data folder}"
TEXT="${3:-ışığı gören çocuk https://example.com/a?b=1 hızlı yazınca harf kaybolmasın 0123456789}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUNDLE="$("$REPO/scripts/bundle-id.sh")"
WORK="$(mktemp -d)"
trap 'pkill -f "lldb -s $WORK/" 2>/dev/null || true; rm -rf "$WORK"' EXIT

xcrun simctl terminate "$SIM" "$BUNDLE" 2>/dev/null || true
# Suggestions off and no first-launch guide, as every test launch (scripts/test-launch.mts).
xcrun simctl launch "$SIM" "$BUNDLE" -settings.searchSuggestions NO -WBTestNoRemoteGuide YES -icloud.sync NO -settings.showHints NO -settings.restoreTabs NO >/dev/null
sleep 4
PID="$(pgrep -f "Devices/$SIM/.*Browser.app/Browser" | head -1)"
[[ -n "$PID" ]] || { echo "the app is not running in $SIM" >&2; exit 2; }

cat >"$WORK/commands" <<EOF
command script import $REPO/scripts/typing/field_writes.py
process attach --pid $PID
breakpoint set -n "-[UITextField setText:]"
breakpoint command add -F field_writes.hit 1
breakpoint set -n "-[UISearchBar setText:]"
breakpoint command add -F field_writes.hit 2
continue
EOF
timeout 180 lldb -s "$WORK/commands" >"$WORK/lldb.log" 2>&1 &
# lldb prints nothing once the process runs again; its echo of the last command is the sign.
for _ in $(seq 60); do grep -q "^(lldb) continue" "$WORK/lldb.log" && break; sleep 0.5; done
grep -q "^(lldb) continue" "$WORK/lldb.log" || { cat "$WORK/lldb.log" >&2; exit 2; }
sleep 2

# The start page has focus on its search field; select opens the search screen.
TEST_RUNNER_WB_KEYS="wait:1,select,wait:3,type:$TEXT,wait:3" xcodebuild test-without-building \
    -project "$REPO/Browser.xcodeproj" -scheme Browser -destination "platform=tvOS Simulator,id=$SIM" \
    -derivedDataPath "$DERIVED" -only-testing:BrowserUITests/RemotePresses/testPressSequence \
    >"$WORK/test.log" 2>&1 || { tail -20 "$WORK/test.log" >&2; exit 2; }

pkill -f "lldb -s $WORK/" 2>/dev/null || true
sleep 1
WRITES="$(grep -a -c "^WB-WRITE" "$WORK/lldb.log" || true)"
grep -a "^WB-WRITE" "$WORK/lldb.log" || true
echo "$WRITES writes to the field while typing ${#TEXT} characters"
xcrun simctl terminate "$SIM" "$BUNDLE" 2>/dev/null || true
[[ "$WRITES" == 0 ]]
