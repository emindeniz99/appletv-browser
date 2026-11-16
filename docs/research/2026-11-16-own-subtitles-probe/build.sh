#!/bin/bash
# Builds the throwaway own-subtitles probe for the tvOS simulator and installs it.
# Usage: build.sh <simulator-udid> [out-dir]
set -euo pipefail
udid=$1
here=$(cd "$(dirname "$0")" && pwd)
out=${2:-$(mktemp -d)}
app=$out/OwnSubsProbe.app
mkdir -p "$app"
sdk=$(xcrun --sdk appletvsimulator --show-sdk-path)
xcrun swiftc -parse-as-library -swift-version 5 -O \
  -target arm64-apple-tvos27.0-simulator -sdk "$sdk" \
  "$here/Probe.swift" -o "$app/OwnSubsProbe"
cat > "$app/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.example.ownsubsprobe</string>
<key>CFBundleExecutable</key><string>OwnSubsProbe</string>
<key>CFBundleName</key><string>OwnSubsProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>27.0</string>
<key>UIDeviceFamily</key><array><integer>3</integer></array>
<key>CFBundleSupportedPlatforms</key><array><string>AppleTVSimulator</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSSpeechRecognitionUsageDescription</key><string>Measures on-device transcription.</string>
</dict></plist>
EOF
codesign -s - --force "$app" >/dev/null 2>&1
xcrun simctl install "$udid" "$app"
echo "installed $app"
