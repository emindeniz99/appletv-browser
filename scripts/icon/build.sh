#!/usr/bin/env bash
# Regenerates the layered tvOS app icon (Back: gradient, Middle: globe, Front: pointer),
# the Top Shelf images and docs/icon.png. Needs only macOS and Xcode's swift.
# Usage, from the repo root: bash scripts/icon/build.sh
set -e
cd "$(dirname "$0")/../.."
r() { xcrun swift scripts/icon/render.swift "$@"; }
APP="Browser/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
for spec in "App Icon|400|240|1x" "App Icon|800|480|2x" "App Icon - App Store|1280|768|1x"; do
  IFS='|' read -r name w h sc <<< "$spec"
  d="$APP/$name.imagestack"
  r "$d/Back.imagestacklayer/Content.imageset/back@$sc.png" "$w" "$h" back 1
  r "$d/Middle.imagestacklayer/Content.imageset/middle@$sc.png" "$w" "$h" middle 0
  r "$d/Front.imagestacklayer/Content.imageset/front@$sc.png" "$w" "$h" front 0
done
for spec in "Top Shelf Image|1920|720|1x" "Top Shelf Image|3840|1440|2x" "Top Shelf Image Wide|2320|720|1x" "Top Shelf Image Wide|4640|1440|2x"; do
  IFS='|' read -r name w h sc <<< "$spec"
  r "$APP/$name.imageset/topshelf@$sc.png" "$w" "$h" back,middle,front 1
done
r docs/icon.png 800 480 back,middle,front 1
echo "Icons regenerated."
