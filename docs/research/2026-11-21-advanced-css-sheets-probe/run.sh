#!/bin/bash
# One probe run against the test server's /advanced-css pages; the log goes to $RUNS/<exp>.log
# (default: $TMPDIR/sheets-probe-runs).
# Usage: run.sh <simulator-udid> <experiment> <seconds> [server, default http://127.0.0.1:8391]
# The test server must be running: /usr/bin/python3 scripts/test-server.py --port 8391
set -uo pipefail
udid=$1 exp=$2 secs=$3 server=${4:-http://127.0.0.1:8391}
dir=${RUNS:-${TMPDIR:-/tmp}/sheets-probe-runs}
mkdir -p "$dir"
xcrun simctl terminate "$udid" dev.example.sheetsprobe >/dev/null 2>&1
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.sheetsprobe \
  -server "$server" -exp "$exp" >"$dir/$exp.log" 2>&1 &
pid=$!
for _ in $(seq "$secs"); do
  sleep 1
  grep -q "] done" "$dir/$exp.log" 2>/dev/null && break
done
xcrun simctl terminate "$udid" dev.example.sheetsprobe >/dev/null 2>&1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
cat "$dir/$exp.log"
