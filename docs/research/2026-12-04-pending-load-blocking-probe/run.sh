#!/bin/bash
# One probe run against the test server's /pending-blocking pages; the log goes to $RUNS/<exp>.log
# (default: $TMPDIR/pending-probe-runs).
# Usage: run.sh <simulator-udid> <mode>-<experiment> <seconds> [server, default http://127.0.0.1:8391]
# It empties the server's /pending-blocking/state first and prints it after the run.
# The test server must be running: /usr/bin/python3 scripts/test-server.py --port 8391
set -uo pipefail
udid=$1 exp=$2 secs=$3 server=${4:-http://127.0.0.1:8391}
dir=${RUNS:-${TMPDIR:-/tmp}/pending-probe-runs}
mkdir -p "$dir"
xcrun simctl terminate "$udid" dev.example.pendingprobe >/dev/null 2>&1
curl -s "$server/pending-blocking/state?reset=1" >/dev/null
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.pendingprobe \
  -server "$server" -exp "$exp" >"$dir/$exp.log" 2>&1 &
pid=$!
for _ in $(seq "$secs"); do
  sleep 1
  grep -q "] done" "$dir/$exp.log" 2>/dev/null && break
done
xcrun simctl terminate "$udid" dev.example.pendingprobe >/dev/null 2>&1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
cat "$dir/$exp.log"
echo "state: $(curl -s "$server/pending-blocking/state")"
