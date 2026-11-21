#!/bin/bash
# One probe run; prints the probe's log. server.py must be running on the port (default 8790).
# Usage: run.sh <simulator-udid> [seconds]
set -uo pipefail
udid=$1 secs=${2:-90}
log=$(mktemp)
xcrun simctl terminate "$udid" dev.example.extensioncssprobe >/dev/null 2>&1
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.extensioncssprobe >"$log" 2>&1 &
pid=$!
for _ in $(seq "$secs"); do
  grep -q '\] done$' "$log" && break
  sleep 1
done
xcrun simctl terminate "$udid" dev.example.extensioncssprobe >/dev/null 2>&1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
cat "$log"
rm -f "$log"
