#!/bin/bash
# Presses Select on one control of the probe, once for each hold, and says what acted.
# Usage: run.sh <simulator-udid> "<launch arguments>" <hold seconds> ...
#   run.sh <udid> "-kind form-button -fix slowselect" 0.1 0.4 0.6 1.0
# LOG=1 also prints the probe's own lines.
set -uo pipefail
udid=$1 arguments=$2
shift 2
press="$(cd "$(dirname "$0")" && pwd)/../../../scripts/sim/press.sh"
log=$(mktemp)
# shellcheck disable=SC2086
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.example.slowselectprobe $arguments >"$log" 2>&1 &
for _ in $(seq 60); do grep -q READY "$log" && break; sleep 0.5; done
sleep 1
grep -q READY "$log" || { echo "$arguments: the probe did not start"; exit 1; }
line="$arguments |"
for hold in "$@"; do
  before=$(grep -c ACTION "$log")
  "$press" 40 --udid "$udid" --duration "$hold"
  sleep 1.5
  line="$line $hold: $(($(grep -c ACTION "$log") - before)) |"
  # form-link: back from the page it opened.
  case $arguments in *form-link*) "$press" 41 --udid "$udid"; sleep 1.2 ;; esac
done
echo "$line"
if [ -n "${LOG:-}" ]; then grep PROBE "$log"; fi
xcrun simctl terminate "$udid" dev.example.slowselectprobe
wait
rm -f "$log"
