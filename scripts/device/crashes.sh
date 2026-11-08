#!/bin/sh
# Pulls the Apple TV's crash reports of the app and prints them readably (crash_report.py):
# exception, termination, the crashing thread's frames, and the build that crashed.
#
# Usage: scripts/device/crashes.sh [--all | --since-install | --mark-install <app>] [file.ips ...]
#   (default)        crashes not printed before on this Mac
#   --all            every crash report of the app the TV still has
#   --since-install  crashes since the last scripts/device/install.sh run on this Mac
#   --mark-install <Browser.app>  records the install time and the binary's UUID with its
#                    build-info.json, so a crash names the commit it came from (install.sh)
#   file.ips ...     prints local files, without the TV
# Environment: WB_ATV_UDID (required for the TV), WB_CRASH_DIR (default
# ~/Library/Caches/appletv-browser/crashes, shared by every checkout on this Mac),
# WB_DERIVED_DATA (also searched for a matching dSYM), WB_WORK_ROOT (default build/ in the repo:
# its DerivedData and each folder in it are searched too; docs/testing.md).
# Reading the TV holds it: run under devlock ("appletv"), as docs/testing.md says.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
store=${WB_CRASH_DIR:-$HOME/Library/Caches/appletv-browser/crashes}
mkdir -p "$store/reports"
builds="$store/builds.txt"
reader="$root/scripts/device/crash_report.py"

derived_args() {
    work=${WB_WORK_ROOT:-$root/build}
    for dir in "${WB_DERIVED_DATA:-}" "$root/build/DerivedData" "${WB_WORK_ROOT:+$WB_WORK_ROOT/DerivedData}" \
        "$work"/DerivedData/*; do
        [ -n "$dir" ] && [ -d "$dir/Build/Products" ] && printf '%s\n' "--derived" "$dir"
    done
}

read_reports() {
    # shellcheck disable=SC2046
    /usr/bin/python3 -I "$reader" --builds "$builds" $(derived_args) "$@"
}

mode=new
case "${1:-}" in
--all) mode=all; shift ;;
--since-install) mode=since; shift ;;
--mark-install)
    app=${2:?--mark-install needs the Browser.app path}
    uuids=$(xcrun dwarfdump --uuid "$app/Browser" | awk '{ print tolower($2) }')
    info=$(tr -d '\n' <"$app/build-info.json")
    for uuid in $uuids; do echo "$uuid $info" >>"$builds"; done
    date +%s >"$store/last-install"
    exit 0
    ;;
esac
if [ $# -gt 0 ]; then
    read_reports "$@"
    exit
fi

udid=${WB_ATV_UDID:?Set WB_ATV_UDID to the Apple TV UDID}
pull=$(mktemp -d)
trap 'rm -rf "$pull"' EXIT
# The whole crash log folder (Retired/ included): devicectl copies a folder, not a pattern.
if ! xcrun devicectl device copy from --device "$udid" --domain-type systemCrashLogs --source / \
    --destination "$pull" >"$pull.log" 2>&1; then
    cat "$pull.log" >&2
    rm -f "$pull.log"
    echo "error: could not read the TV's crash logs" >&2
    exit 1
fi
rm -f "$pull.log"
find "$pull" -name 'Browser-*.ips' -exec cp -p {} "$store/reports/" \;

list=$(mktemp)
for file in "$store/reports"/Browser-*.ips; do
    [ -f "$file" ] || continue
    if [ "$mode" = new ] && grep -qx "$(basename "$file")" "$store/seen" 2>/dev/null; then continue; fi
    echo "$file" >>"$list"
done
if [ "$mode" = since ] && [ ! -f "$store/last-install" ]; then
    # No install recorded on this Mac yet: name how many there are rather than print them all.
    count=$(wc -l <"$list" | tr -d ' ')
    rm -f "$list"
    [ "$count" = 0 ] || echo "$count crash report(s) of the app on the TV; no install recorded yet to count from" \
        "(scripts/device/crashes.sh --all prints them)"
    exit 0
fi
if [ "$mode" = since ]; then
    # By the time in each report's header: the copy's file dates are not the TV's.
    since=$(cat "$store/last-install")
    # shellcheck disable=SC2046
    /usr/bin/python3 -I "$reader" --after "$since" $(cat "$list") >"$list.after"
    mv "$list.after" "$list"
fi
count=$(wc -l <"$list" | tr -d ' ')
if [ "$count" = 0 ]; then
    rm -f "$list"
    exit 0
fi
echo "$count crash report(s) of the app on the TV:"
echo
# shellcheck disable=SC2046
read_reports $(cat "$list")
[ "$mode" = new ] && xargs -n1 basename <"$list" >>"$store/seen"
rm -f "$list"
