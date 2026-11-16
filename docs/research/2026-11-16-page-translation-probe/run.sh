#!/bin/bash
# One probe run in a simulator: relaunch the app on the probe page, sample the
# web content process's phys_footprint every 0.25 s until the page reports its
# result, and print the peak per phase.
#
# Usage: run.sh <sim-udid> <out-dir> <run-name> '<query>' [port]
#   run.sh <udid> /path/out b-entr-1 'engine=bergamot&pair=entr'
# Needs serve.py running on the port (8466 by default).
set -euo pipefail
udid=$1 out=$2 run=$3 query=$4 port=${5:-8466}
here=$(cd "$(dirname "$0")" && pwd)
bid=$("$here/../../../scripts/bundle-id.sh")
url="http://127.0.0.1:$port/probe/?$query&run=$run"
launchd=$(pgrep -f "launchd_sim .*/Devices/$udid/" | head -1)
samples="$out/$run.mem.tsv"
: > "$samples"

xcrun simctl terminate "$udid" "$bid" 2>/dev/null || true
sleep 1
xcrun simctl launch "$udid" "$bid" -settings.restoreTabs NO -WBOpenURL "$url" >/dev/null
start=$(date +%s)
while :; do
  for pid in $(pgrep -P "$launchd" -f WebContent || true); do
    kb=$(footprint -p "$pid" 2>/dev/null | awk '/phys_footprint:/ {v=$2; u=$3; if (u=="GB") v*=1048576; else if (u=="MB") v*=1024; print int(v); exit}')
    [ -n "$kb" ] && printf '%s\t%s\t%s\n' "$(python3 -I -c 'import time;print(time.time())')" "$pid" "$kb" >> "$samples"
  done
  if grep -q "\"run\": \"$run\", \"result\"" "$out/results.jsonl" 2>/dev/null; then break; fi
  if [ $(( $(date +%s) - start )) -gt 900 ]; then echo "timeout"; break; fi
  sleep 0.25
done
sleep 1.5
for pid in $(pgrep -P "$launchd" -f WebContent || true); do
  footprint -p "$pid" 2>/dev/null | awk -v p="$pid" '/phys_footprint:/ {print "after\t" p "\t" $2 $3}'
done
python3 -I "$here/summarize.py" "$out" "$run"
