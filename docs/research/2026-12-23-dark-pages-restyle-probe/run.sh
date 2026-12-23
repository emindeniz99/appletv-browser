#!/bin/bash
# Runs the installed probe once and prints its table (Probe.swift says what the columns are).
# Usage: run.sh <simulator-udid> <seconds at most> [probe arguments, such as -rows 20000 -runs 3]
set -uo pipefail
udid=$1 secs=$2
shift 2
log=$(mktemp)
timeout "$secs" xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.restyleprobe "$@" \
  >"$log" 2>&1 &
pid=$!
while kill -0 "$pid" 2>/dev/null && ! grep -q '^done' "$log"; do sleep 1; done
timeout 30 xcrun simctl terminate "$udid" dev.example.restyleprobe >/dev/null 2>&1
wait "$pid" 2>/dev/null
grep -v '^$' "$log"
grep -q '^done' "$log"
