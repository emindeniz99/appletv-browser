#!/bin/bash
# Measures what AVFoundation on this Mac accepts of a playlist's variables, against server.py on
# 127.0.0.1. No simulator, no app. Usage: run.sh [port] (needs Xcode's Swift).
# For docs/research/2026-12-22-hls-variable-limits.md.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
port=${1:-18941}
work=$(mktemp -d)
server=""
cleanup() {
    if [ -n "$server" ]; then kill "$server" && wait "$server" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
swiftc -O -swift-version 6 -o "$work/run" "$here/main.swift"
python3 -I "$here/server.py" "$port" >"$work/asked.log" &
server=$!
sleep 1
"$work/run" "$port" earlier/0 later/0 \
    count/100 count/1000 count/10000 count/100000 \
    uses/100 uses/1000 uses/10000 \
    length/1000 length/4000 length/8000 length/16000 length/64000 length/250000 length/1000000 \
    plain/1000 plain/8000 plain/64000 plain/1000000
echo "variants asked for:"
sort -u "$work/asked.log"
