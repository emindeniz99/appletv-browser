#!/bin/bash
# Builds and runs the probe on this Mac; prints its report. Exit 1 means the page read a name.
# Usage: run.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun swiftc -swift-version 5 -O "$here/Probe.swift" -o "$out/probe" 2>&1 | grep -v 'warning:' || true
"$out/probe" "$root/Packages/BrowserCore/Sources/BrowserCore/PageFunctions.swift"
