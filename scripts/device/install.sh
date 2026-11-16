#!/bin/sh
# Builds the app from this checkout, installs it on the Apple TV and launches it, the one way
# to put a build on the device (docs/testing.md, Installing on the Apple TV):
#   - stamps the build with its commit, branch and time (Settings shows it, and so does the
#     launch line in the diagnostics log), so nobody guesses which build the TV runs;
#   - stops every running copy first, because installing over a running app left a stale
#     process in front that ignored every press;
#   - checks that exactly one copy runs afterwards.
# Usage: scripts/device/install.sh [--no-build] [--agent] [--behind-main]
#   It refuses a checkout that lacks a commit of origin/main: the TV is the owner's, and a
#   branch cut before a fix would take that fix away from them (2026-11-07: a branch build
#   replaced the stuck-pointer fix while the owner was about to test it). Merge origin/main
#   first, or pass --behind-main for a deliberate older build (a bisect, say).
#   Before installing it prints the app's crash reports from the TV since the previous install
#   (scripts/device/crashes.sh), so whoever installs next sees them; afterwards it records the
#   new build's binary UUID, so a later crash names its commit.
#   --agent launches with a fresh random secret and agent access, and writes the connection file
#   scripts/remote/wb.mts reads (docs/testing.md, Reading the screen as text). Needs WB_ATV_IP
#   and mise (it runs wb.mts on the Bun mise.toml pins).
# Environment: WB_ATV_UDID (required), WB_DERIVED_DATA (default build/DerivedData), WB_ATV_IP
# (with --agent), WB_AGENT_REMOTE (the connection file; wb.mts's default otherwise), WB_WORK_ROOT
# (the compile cache's folder, through scripts/xcodebuild.sh).
# Hold the "appletv" lock around it, and run the build under "xcode-build" (scripts/lock.sh).
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
udid=${WB_ATV_UDID:?Set WB_ATV_UDID to the Apple TV UDID}
derived=${WB_DERIVED_DATA:-$root/build/DerivedData}
app="$derived/Build/Products/Release-appletvos/Browser.app"
build=1
agent=0
behind=0
for arg in "$@"; do
    case "$arg" in
    --no-build) build=0 ;;
    --agent) agent=1 ;;
    --behind-main) behind=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done
if [ "$agent" = 1 ]; then
    : "${WB_ATV_IP:?Set WB_ATV_IP to the Apple TV address for --agent}"
fi

commit=$(git -C "$root" rev-parse --short=12 HEAD)
if [ -n "$(git -C "$root" status --porcelain | head -1)" ]; then
    commit="$commit-dirty"
fi
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)

if [ "$behind" = 0 ]; then
    git -C "$root" fetch -q origin main || echo "warning: could not fetch origin/main" >&2
    missing=$(git -C "$root" rev-list --count HEAD..origin/main)
    if [ "$missing" != 0 ]; then
        echo "error: this checkout lacks $missing commit(s) of origin/main; merge it first" >&2
        echo "       (or pass --behind-main for a deliberate older build)" >&2
        exit 1
    fi
fi

if [ "$build" = 1 ]; then
    log="$derived/install-build.log"
    mkdir -p "$derived"
    # No pipe: the build's own exit status decides.
    if ! "$root/scripts/xcodebuild.sh" -project "$root/Browser.xcodeproj" -scheme Browser -configuration Release \
        -destination 'generic/platform=tvOS' -derivedDataPath "$derived" -allowProvisioningUpdates \
        WB_BUILD_COMMIT="$commit" WB_BUILD_BRANCH="$branch" build >"$log" 2>&1; then
        grep -E "error:" "$log" | head -20 >&2
        echo "error: the build failed; full log in $log" >&2
        exit 1
    fi
fi
[ -f "$app/build-info.json" ] || { echo "No build at $app" >&2; exit 1; }
echo "build: $(cat "$app/build-info.json")"
# The id this build was made with (APP_BUNDLE_ID, README.md Names), not one named here.
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")

# Crashes since the previous install, before this one replaces the build that made them.
crashes=$("$root/scripts/device/crashes.sh" --since-install 2>&1) || echo "warning: could not read crash reports" >&2
if [ -n "$crashes" ]; then
    echo "warning: the app crashed on the TV since the previous install" >&2
    printf '%s\n' "$crashes" >&2
fi

pids() {
    xcrun devicectl device info processes --device "$udid" 2>/dev/null \
        | awk '/Browser\.app\/Browser[[:space:]]*$/ { print $1 }'  # devicectl pads lines with spaces
}
for pid in $(pids); do
    xcrun devicectl device process terminate --device "$udid" --pid "$pid" >/dev/null 2>&1 || true
done
xcrun devicectl device install app --device "$udid" "$app" >/dev/null
"$root/scripts/device/crashes.sh" --mark-install "$app" || echo "warning: could not record the build for crash reports" >&2
if [ "$agent" = 1 ]; then
    # wb.mts makes the secret, launches with it and writes the connection file; nothing prints it.
    mise -C "$root" exec -- bun "$root/scripts/remote/wb.mts" launch --device "$udid" --host "$WB_ATV_IP"
else
    # A sleeping TV refuses to start an app ("System is asleep - foreground app launch
    # forbidden"); the build is installed all the same and starts when someone opens it.
    if ! launch=$(xcrun devicectl device process launch --device "$udid" --terminate-existing "$bundle" 2>&1); then
        if printf '%s\n' "$launch" | grep -q 'System is asleep'; then
            echo "installed: $commit ($branch); the TV is asleep, so the app was not started"
            exit 0
        fi
        printf '%s\n' "$launch" >&2
        exit 1
    fi
fi
sleep 4
running=$(pids | wc -l | tr -d ' ')
if [ "$running" != 1 ]; then
    echo "error: $running copies of the app run on the TV; expected 1" >&2
    exit 1
fi
echo "installed and running: $commit ($branch)"
