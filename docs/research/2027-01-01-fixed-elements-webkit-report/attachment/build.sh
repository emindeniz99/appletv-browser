#!/bin/bash
# Builds FixedElements.swift for an iOS simulator and installs it.
# Usage: build.sh <simulator-udid> [out-dir]
# Then: xcrun simctl launch --console-pty <simulator-udid> dev.example.fixedelements -start range
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
udid=$1
app=${2:-$here/build}/FixedElements.app
mkdir -p "$app"
root=$(xcrun --sdk iphonesimulator --show-sdk-path)
SDKROOT="$root" xcrun swiftc -parse-as-library -swift-version 5 -O \
  -target "$(uname -m)-apple-ios17.0-simulator" -sdk "$root" "$here/FixedElements.swift" -o "$app/FixedElements"
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.example.fixedelements</string>
<key>CFBundleExecutable</key><string>FixedElements</string>
<key>CFBundleName</key><string>FixedElements</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign -s - --force "$app" >/dev/null 2>&1
xcrun simctl install "$udid" "$app"
echo "installed $app"
