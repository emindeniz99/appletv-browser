#!/bin/sh
# Saves what the Apple TV shows right now, full size and a 960-pixel-wide copy that is cheap to
# read (an agent's image budget, a chat message).
# Usage: scripts/device/screenshot.sh <out.png>   (the small copy is <out>-small.png)
# Environment: WB_ATV_UDID (required). On a 3440 x 1440 TV the capture comes out cropped at
# the right (docs/testing.md).
set -eu
udid=${WB_ATV_UDID:?Set WB_ATV_UDID to the Apple TV UDID}
out=${1:?usage: scripts/device/screenshot.sh <out.png>}
xcrun devicectl device capture screenshot --device "$udid" --destination "$out" >/dev/null
small="${out%.png}-small.png"
sips -Z 960 "$out" --out "$small" >/dev/null
echo "$out"
echo "$small"
