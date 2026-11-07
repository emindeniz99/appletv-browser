#!/bin/sh
# Builds the app from this checkout, installs it on the Apple TV and launches it, the one way
# to put a build on the device (docs/testing.md, Installing on the Apple TV):
#   - stamps the build with its commit, branch and time (Settings shows it, and so does the
#     launch line in the diagnostics log), so nobody guesses which build the TV runs;
#   - stops every running copy first, because installing over a running app left a stale
#     process in front that ignored every press;
#   - checks that exactly one copy runs afterwards.
# Usage: scripts/device/install.sh [--no-build]
# Environment: WB_ATV_UDID (required), WB_DERIVED_DATA (default build/DerivedData).
# Hold the devlock "appletv" slot around it, and run the build under "xcode-build".
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
udid=${WB_ATV_UDID:?Set WB_ATV_UDID to the Apple TV UDID}
derived=${WB_DERIVED_DATA:-$root/build/DerivedData}
app="$derived/Build/Products/Release-appletvos/Browser.app"
bundle=local.appletvbrowser

commit=$(git -C "$root" rev-parse --short=12 HEAD)
if [ -n "$(git -C "$root" status --porcelain | head -1)" ]; then
    commit="$commit-dirty"
fi
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)

if [ "${1:-}" != "--no-build" ]; then
    log="$derived/install-build.log"
    mkdir -p "$derived"
    # No pipe: the build's own exit status decides.
    if ! xcodebuild -project "$root/Browser.xcodeproj" -scheme Browser -configuration Release \
        -destination 'generic/platform=tvOS' -derivedDataPath "$derived" -allowProvisioningUpdates \
        WB_BUILD_COMMIT="$commit" WB_BUILD_BRANCH="$branch" build >"$log" 2>&1; then
        grep -E "error:" "$log" | head -20 >&2
        echo "error: the build failed; full log in $log" >&2
        exit 1
    fi
fi
[ -f "$app/build-info.json" ] || { echo "No build at $app" >&2; exit 1; }
echo "build: $(cat "$app/build-info.json")"

pids() {
    xcrun devicectl device info processes --device "$udid" 2>/dev/null \
        | awk '/Browser\.app\/Browser[[:space:]]*$/ { print $1 }'  # devicectl pads lines with spaces
}
for pid in $(pids); do
    xcrun devicectl device process terminate --device "$udid" --pid "$pid" >/dev/null 2>&1 || true
done
xcrun devicectl device install app --device "$udid" "$app" >/dev/null
xcrun devicectl device process launch --device "$udid" --terminate-existing "$bundle" >/dev/null
sleep 4
running=$(pids | wc -l | tr -d ' ')
if [ "$running" != 1 ]; then
    echo "error: $running copies of the app run on the TV; expected 1" >&2
    exit 1
fi
echo "installed and running: $commit ($branch)"
