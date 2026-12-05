#!/bin/bash
# The build for other people (docs/testing.md, The distribution build): Release for the Apple TV
# with every testing flag, agent access and the inspectable switch compiled out
# (Config/Distribution.xcconfig, through scripts/xcodebuild.sh with WB_DISTRIBUTION=YES), into
# $WB_WORK_ROOT/DerivedData/<checkout folder>-distribution, under the xcode-build lock. Then
# scripts/lint/distribution-build.py reads the binaries and fails on any flag's name or agent
# access type left in them. Prints the app.
#   mise run build:distribution [-- --unsigned | --device <apple-tv-udid>] [more xcodebuild arguments]
# Signed by default, with -allowProvisioningUpdates, so it needs DEVELOPMENT_TEAM and an
# APP_BUNDLE_ID of your own in Config/Local.xcconfig (README.md, Names). --unsigned builds without
# signing, which is all the check needs (mise run lint:distribution); it cannot be installed.
# --device builds for that one paired Apple TV and lets automatic signing register it with your
# team (-allowProvisioningDeviceRegistration). A build for any tvOS device registers no device, so
# its profile lacks a TV the team has never seen, such as a new free account's first one
# (docs/install-with-an-agent.md).
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=${WB_WORK_ROOT:-$root/build}
derived="$work/DerivedData/$(basename "$root")-distribution"
signing=(-allowProvisioningUpdates)
destination='generic/platform=tvOS'
case "${1:-}" in
--unsigned)
    signing=(CODE_SIGNING_ALLOWED=NO)
    shift
    ;;
--device)
    destination="id=${2:?--device needs the Apple TV UDID (xcrun devicectl list devices)}"
    signing=(-allowProvisioningUpdates -allowProvisioningDeviceRegistration)
    shift 2
    ;;
esac
commit=$(git -C "$root" rev-parse --short=12 HEAD)
if [ -n "$(git -C "$root" status --porcelain | head -1)" ]; then
    commit="$commit-dirty"
fi
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)
"$root/scripts/lock.sh" run xcode-build "Distribution build ($(basename "$root"))" 1800 -- env WB_WORK_ROOT="$work" \
    WB_DISTRIBUTION=YES "$root/scripts/xcodebuild.sh" -project "$root/Browser.xcodeproj" -scheme Browser \
    -configuration Release -destination "$destination" -derivedDataPath "$derived" "${signing[@]}" \
    WB_BUILD_COMMIT="$commit" WB_BUILD_BRANCH="$branch" "$@" build -quiet
app="$derived/Build/Products/Release-appletvos/Browser.app"
python -I "$root/scripts/lint/distribution-build.py" "$app"
echo "$app"
