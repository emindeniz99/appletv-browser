#!/bin/bash
# The build to iterate with (docs/testing.md#iterating-on-a-change): Debug, for one simulator (one
# architecture), through the compile cache (scripts/xcodebuild.sh) under the xcode-build lock, into
# $WB_WORK_ROOT/DerivedData/<checkout folder>, the folder ui:only builds into too. Prints the app.
#   mise run build:sim -- <sim-udid> [more xcodebuild arguments]
# Through mise, WB_WORK_ROOT comes from mise.local.toml, so the cache is the one every checkout
# shares; a bare scripts/xcodebuild.sh in a shell without it fills build/xcode-cas instead.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=${WB_WORK_ROOT:-$root/build}
derived="$work/DerivedData/$(basename "$root")"
[ $# -ge 1 ] || { echo "usage: mise run build:sim -- <sim-udid> [xcodebuild arguments]" >&2; exit 2; }
sim=$1
shift
"$root/scripts/lock.sh" run xcode-build "Debug build for a simulator ($(basename "$root"))" 1800 -- env WB_WORK_ROOT="$work" \
    "$root/scripts/xcodebuild.sh" -project "$root/Browser.xcodeproj" -scheme Browser -configuration Debug \
    -destination "platform=tvOS Simulator,id=$sim" -derivedDataPath "$derived" "$@" build -quiet
echo "$derived/Build/Products/Debug-appletvsimulator/Browser.app"
