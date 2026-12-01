#!/bin/bash
# One probe run; prints the probe's log. server.py must be running on the port (default 8791).
# Usage: run.sh <simulator-udid> [seconds] [-only <setup>]
set -uo pipefail
udid=$1 secs=${2:-90}
shift $(( $# < 2 ? $# : 2 ))
log=$(mktemp)
xcrun simctl terminate "$udid" dev.example.videonamesprobe >/dev/null 2>&1
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.videonamesprobe "$@" >"$log" 2>&1 &
pid=$!
for _ in $(seq "$secs"); do
  grep -q '\] done$' "$log" && break
  sleep 1
done
xcrun simctl terminate "$udid" dev.example.videonamesprobe >/dev/null 2>&1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
cat "$log"
rm -f "$log"
