#!/bin/bash
# Builds the throwaway bare web view for the tvOS simulator and installs it.
# Usage: build.sh <simulator-udid> <out-dir> [folder of content rule lists, name.json]
set -euo pipefail
udid=$1
here=$(cd "$(dirname "$0")" && pwd)
out=$2
app=$out/BareWebView.app
mkdir -p "$app"
sdk=$(xcrun --sdk appletvsimulator --show-sdk-path)
SDKROOT="$sdk" xcrun swiftc -parse-as-library -swift-version 5 -O \
  -target arm64-apple-tvos27.0-simulator -sdk "$sdk" \
  "$here/Bare.swift" -o "$app/BareWebView"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.example.barewebview</string>
<key>CFBundleExecutable</key><string>BareWebView</string>
<key>CFBundleName</key><string>BareWebView</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>AppleTVSimulator</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict></plist>
PLIST
if [ -n "${3:-}" ]; then rm -rf "$app/lists"; cp -R "$3" "$app/lists"; fi
codesign -s - --force "$app" >/dev/null 2>&1
timeout 180 xcrun simctl install "$udid" "$app"
echo "installed $app"
