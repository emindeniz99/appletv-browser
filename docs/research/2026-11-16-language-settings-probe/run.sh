#!/bin/bash
# One probe run against the test server's /languages page; the log goes to $RUNS/<name>.log (default: $TMPDIR/languages-probe-runs).
# Usage: run.sh <simulator-udid> <name> <seconds> [probe launch arguments...]
# The test server must be running: /usr/bin/python3 scripts/test-server.py --port 8160
set -uo pipefail
udid=$1 name=$2 secs=$3
shift 3
dir=${RUNS:-${TMPDIR:-/tmp}/languages-probe-runs}
mkdir -p "$dir"
xcrun simctl terminate "$udid" dev.example.languagesprobe >/dev/null 2>&1
curl -s "http://127.0.0.1:8160/test-state?reset=1" >/dev/null
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.languagesprobe \
  -url http://127.0.0.1:8160/languages "$@" >"$dir/$name.log" 2>&1 &
pid=$!
sleep "$secs"
xcrun simctl io "$udid" screenshot "$dir/$name.png" >/dev/null 2>&1
xcrun simctl terminate "$udid" dev.example.languagesprobe >/dev/null 2>&1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
cat "$dir/$name.log"
