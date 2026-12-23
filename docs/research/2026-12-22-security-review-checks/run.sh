#!/bin/bash
# Runs the checks of docs/audits/2026-12-22-review-since-1203.md and prints what they find. They
# compile this checkout's own BrowserCore sources on the Mac, listen on 127.0.0.1 only, and write
# to a temporary folder. No simulator, no app. Usage: run.sh [port] (needs Xcode's Swift).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
core="$here/../../../Packages/BrowserCore/Sources/BrowserCore"
port=${1:-18931}
work=$(mktemp -d)
server=""
cleanup() {
    if [ -n "$server" ]; then kill "$server" && wait "$server" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT

# Top-level code must sit in a file named main.swift when several files are compiled.
build() { # <name> <check> <sources>...
    mkdir "$work/$1"
    cp "$here/$2" "$work/$1/main.swift"
    local out="$work/$1/run"
    shift 2
    swiftc -O -swift-version 6 -o "$out" "$(dirname "$out")/main.swift" "$@"
}

echo "== numbers.swift: Int(_: Double) with a segment end of 1e300"
build numbers numbers.swift
"$work/numbers/run" 30.4
status=0
(exec 2>/dev/null; "$work/numbers/run" 1e300) 2>/dev/null || status=$?
echo "1e300 s ends the process with status $status (133 is a trap)"

echo "== playlist-variables.swift: PlaylistRewrite with variables that name each other"
build variables playlist-variables.swift "$core/PlaylistRewrite.swift" "$core/SegmentMirrors.swift"
"$work/variables/run"

echo "== page.swift: the third-party list and a video's currentTime, in the Mac's WebKit"
# The list's own part of the file: what follows infers a video's hosts and needs more of BrowserCore.
sed '/enum VideoHostInference/,$d' "$core/SiteRules.swift" >"$work/SiteRules.swift"
build page page.swift "$work/SiteRules.swift" "$core/RuleListIdentifier.swift"
python3 -I "$here/server.py" "$port" >"$work/hits.log" &
server=$!
sleep 1
"$work/page/run" "$port"
echo "requests that reached the third-party host:"
sort "$work/hits.log"
