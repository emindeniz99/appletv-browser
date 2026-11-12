#!/bin/sh
# Prints the app's bundle id, APP_BUNDLE_ID, as this checkout builds it: the last assignment in
# Config/Local.xcconfig (gitignored, your own id) or else the default in Config/Signing.xcconfig.
# Scripts call it instead of naming the id, so a build with your own id is the one they launch,
# install and read (README.md, Names). The Top Shelf extension is "<id>.topshelf" and the App
# Group "group.<id>".
# Usage: scripts/bundle-id.sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
value() {
    [ -f "$1" ] || return 0
    # `//` starts a comment in an xcconfig; the last assignment wins, as in Xcode.
    sed -n -E 's#//.*$##; s/^[[:space:]]*APP_BUNDLE_ID[[:space:]]*=[[:space:]]*([^[:space:]]*)[[:space:]]*$/\1/p' "$1" \
        | tail -1
}
id=$(value "$root/Config/Local.xcconfig")
[ -n "$id" ] || id=$(value "$root/Config/Signing.xcconfig")
case "$id" in
"" | *'$'*)
    echo "error: no plain APP_BUNDLE_ID in Config/Local.xcconfig or Config/Signing.xcconfig" >&2
    exit 1
    ;;
esac
printf '%s\n' "$id"
