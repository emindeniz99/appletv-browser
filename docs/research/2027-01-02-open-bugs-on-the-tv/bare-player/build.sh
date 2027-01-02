#!/bin/bash
# Builds the bare player for a real Apple TV without an Xcode project and without asking Apple's servers for
# anything: signed by hand with a provisioning profile this Mac already has, which must be a wildcard one
# ("tvOS Team Provisioning Profile: *") that names the TV.
#
#   build.sh <profile.mobileprovision> <signing identity> <output folder>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
profile=$1 identity=$2 out=$3
app=$out/BarePlayer.app
id=local.bareplayer.probe
rm -rf "$app" && mkdir -p "$app"
# A moving picture and a tone at about -80 dB, in a lossless codec: a real track that nobody can hear. run.mts
# measures it before it goes to the TV.
[ -f "$out/clip.mp4" ] || ffmpeg -v error -f lavfi -i testsrc2=size=1280x720:rate=30:duration=120 \
    -f lavfi -i "sine=frequency=440:duration=120" -af volume=-62dB -sample_fmt s32p \
    -c:v h264_videotoolbox -b:v 2M -c:a alac -pix_fmt yuv420p "$out/clip.mp4"
cp "$out/clip.mp4" "$app/"
xcrun --sdk appletvos swiftc -parse-as-library -swift-version 6 -default-isolation MainActor -target arm64-apple-tvos26.0 -O "$here/App.swift" -o "$app/BarePlayer"
cat >"$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>BarePlayer</string>
<key>CFBundleExecutable</key><string>BarePlayer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>AppleTVOS</string></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>MinimumOSVersion</key><string>26.0</string>
<key>UIDeviceFamily</key><array><integer>3</integer></array>
<key>UIRequiredDeviceCapabilities</key><array><string>arm64</string></array>
<key>UIBackgroundModes</key><array><string>audio</string></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
cp "$profile" "$app/embedded.mobileprovision"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
security cms -D -i "$profile" >"$work/profile.plist"
team=$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$work/profile.plist")
cat >"$work/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>$team.$id</string>
<key>com.apple.developer.team-identifier</key><string>$team</string>
<key>get-task-allow</key><true/>
</dict></plist>
PLIST
codesign --force --sign "$identity" --entitlements "$work/entitlements.plist" --generate-entitlement-der "$app"
codesign --verify --strict --verbose=1 "$app"
echo "$app"
