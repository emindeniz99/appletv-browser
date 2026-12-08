#!/bin/bash
# Builds ats-probe.swift into small apps whose Info.plist carries one App Transport Security
# dictionary each, and runs them: on the Mac, and with a simulator UDID also in a tvOS simulator.
# Each prints OK or FAIL for an http request to a named host (example.com).
#
#   bash docs/research/2026-12-07-webby-audit-ui/ats-probe.sh [<tvos-sim-udid>] [<built Browser.app>]
#
# With a built app, a fourth variant, `built`, carries that app's own ATS dictionary as the build
# wrote it into its Info.plist (added 2026-12-08 to check the fix on the built app).
# The simulator apps are uninstalled again at the end. Results of 2026-12-07 are in
# ../2026-12-07-webby-audit-ui.md (finding M1).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
sim=${1:-}
built=${2:-}

names="none arbitraryOnly both"
[ -z "$built" ] || names="$names built"
# The ATS dictionary of each variant; `both` is what Browser/Resources/Info.plist held until
# 2026-12-08.
ats() {
    case $1 in
    none) ;;
    arbitraryOnly) echo "<key>NSAllowsArbitraryLoads</key><true/>" ;;
    both) echo "<key>NSAllowsArbitraryLoads</key><true/><key>NSAllowsArbitraryLoadsInWebContent</key><true/>" ;;
    built) plutil -extract NSAppTransportSecurity xml1 -o - "$built/Info.plist" | sed -n '/^<dict>/,/^<\/dict>/p' | sed '1d;$d' ;;
    esac
}

plist() { # name, extra keys
    cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>example.atsprobe.$1</string>
<key>CFBundleExecutable</key><string>probe</string>
<key>CFBundleName</key><string>probe</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
$2
<key>NSAppTransportSecurity</key><dict>$(ats "$1")</dict>
</dict></plist>
EOF
}

echo "macOS:"
swiftc -o "$work/probe-mac" "$here/ats-probe.swift"
for name in $names; do
    app="$work/mac-$name.app/Contents"
    mkdir -p "$app/MacOS"
    cp "$work/probe-mac" "$app/MacOS/probe"
    plist "$name" "" >"$app/Info.plist"
    codesign -s - --force "$work/mac-$name.app" >/dev/null 2>&1
    printf '  %-14s ' "$name"
    "$app/MacOS/probe"
done

[ -n "$sim" ] || exit 0
echo "tvOS simulator:"
sdk=$(xcrun --sdk appletvsimulator --show-sdk-path)
version=$(xcrun --sdk appletvsimulator --show-sdk-version)
swiftc -target "arm64-apple-tvos$version-simulator" -sdk "$sdk" -o "$work/probe-tv" "$here/ats-probe.swift" 2>/dev/null
for name in $names; do
    app="$work/tv-$name.app"
    mkdir -p "$app"
    cp "$work/probe-tv" "$app/probe"
    plist "$name" "<key>CFBundleSupportedPlatforms</key><array><string>AppleTVSimulator</string></array>
<key>MinimumOSVersion</key><string>$version</string>
<key>UIDeviceFamily</key><array><integer>3</integer></array>" >"$app/Info.plist"
    codesign -s - --force "$app" >/dev/null 2>&1
    xcrun simctl install "$sim" "$app"
    printf '  %-14s ' "$name"
    timeout 40 xcrun simctl launch --console-pty --terminate-running-process "$sim" "example.atsprobe.$name" 2>&1 \
        | grep -E '^(OK|FAIL)' || echo "no answer"
    xcrun simctl uninstall "$sim" "example.atsprobe.$name"
done
