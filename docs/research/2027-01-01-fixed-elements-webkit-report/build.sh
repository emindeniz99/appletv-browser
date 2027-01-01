#!/bin/bash
# Builds the example for a tvOS or an iOS simulator and installs it.
# Usage: build.sh tv|ios <simulator-udid> <out-dir>
# Run it: xcrun simctl launch --console-pty <simulator-udid> dev.example.fixedelements -start caret
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
udid=$2
app=$3/$1/FixedElements.app
case $1 in
  tv) sdk=appletvsimulator target=arm64-apple-tvos27.0-simulator platform=AppleTVSimulator family=3 ;;
  ios) sdk=iphonesimulator target=arm64-apple-ios27.0-simulator platform=iPhoneSimulator family=1 ;;
  *) echo "tv or ios, not $1" >&2; exit 2 ;;
esac
mkdir -p "$app"
root=$(xcrun --sdk "$sdk" --show-sdk-path)
SDKROOT="$root" xcrun swiftc -parse-as-library -swift-version 5 -O \
  -target "$target" -sdk "$root" "$here/Fixed.swift" -o "$app/FixedElements"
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
<key>CFBundleSupportedPlatforms</key><array><string>$platform</string></array>
<key>UIDeviceFamily</key><array><integer>$family</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign -s - --force "$app" >/dev/null 2>&1
timeout 180 xcrun simctl install "$udid" "$app"
echo "installed $app"
