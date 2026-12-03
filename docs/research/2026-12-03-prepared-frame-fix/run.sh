#!/bin/bash
# One probe run in the tvOS simulator; prints the probe's log. build.sh installs it first.
# Usage: run.sh <simulator-udid> [seconds]
set -uo pipefail
udid=$1 secs=${2:-60}
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
log=$(mktemp)
xcrun simctl terminate "$udid" dev.example.preparedframeprobe >/dev/null 2>&1
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.preparedframeprobe \
  -functions "$root/Packages/BrowserCore/Sources/BrowserCore/PageFunctions.swift" >"$log" 2>&1 &
pid=$!
for _ in $(seq "$secs"); do
  grep -q '\] done$' "$log" && break
  sleep 1
done
xcrun simctl terminate "$udid" dev.example.preparedframeprobe >/dev/null 2>&1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
cat "$log"
rm -f "$log"
