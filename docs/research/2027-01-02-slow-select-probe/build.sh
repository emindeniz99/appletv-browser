#!/bin/bash
# Builds the probe with the browser's SlowSelect.swift and installs it in an Apple TV simulator.
# Usage: build.sh <simulator-udid> [out-dir]
set -euo pipefail
udid=$1
here=$(cd "$(dirname "$0")" && pwd)
out=${2:-$(mktemp -d)}
app=$out/SlowSelectProbe.app
mkdir -p "$app"
cp "$here/Probe.swift" "$out/main.swift"
xcrun --sdk appletvsimulator swiftc -swift-version 5 -target arm64-apple-tvos26.0-simulator \
  "$out/main.swift" "$here/../../../Browser/App/SlowSelect.swift" -o "$app/SlowSelectProbe"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.example.slowselectprobe</string>
<key>CFBundleExecutable</key><string>SlowSelectProbe</string>
<key>CFBundleName</key><string>SlowSelectProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>AppleTVSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>3</integer></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign -s - --force "$app" >/dev/null 2>&1
xcrun simctl install "$udid" "$app"
echo "installed $app"
