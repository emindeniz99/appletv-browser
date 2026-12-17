#!/bin/zsh -f
# One measured variant: copies the forms to try into the app's Caches (measure-hook.patch reads
# them), launches the app on the frame page and waits for `runs` reports from frames-server.py.
# usage: SEQ=0|1 run-variant.sh <udid> <port> <label> original|strip|none <forms-dir-or-""> <results> [n] [runs]
# EXTRA="-settings.cookieBanners off" adds launch arguments (split on spaces).
# Works from any folder.
set -eu
udid=$1 port=$2 label=$3 variant=$4 stripdir=$5 results=$6 n=${7:-30} runs=${8:-8}
bundle=$("${0:A:h}/../../../scripts/bundle-id.sh")
data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
rm -rf "$data/Library/Caches/inject-strip"
if [[ -n "$stripdir" ]]; then cp -R "$stripdir" "$data/Library/Caches/inject-strip"; fi
xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
before=$(grep -c "\"label\": \"$label\"" "$results" 2>/dev/null || true)
xcrun simctl launch "$udid" "$bundle" -settings.searchSuggestions NO -XVariant "$variant" ${=EXTRA:-} \
  -WBOpenURL "http://127.0.0.1:$port/frames?n=$n&runs=$runs&label=$label&seq=${SEQ:-0}" >/dev/null
for _ in {1..240}; do
  have=$(grep -c "\"label\": \"$label\"" "$results" 2>/dev/null || true)
  (( have - before >= runs )) && { echo "$label: $runs runs"; exit 0; }
  /bin/sleep 0.5
done
echo "$label: timed out with $((have - before)) runs" >&2
exit 1
