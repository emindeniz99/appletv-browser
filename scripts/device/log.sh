#!/bin/bash
# Prints the app's diagnostics log (Library/Caches/Diagnostics/wb.log) from the Apple TV.
#
# Usage: scripts/device/log.sh [--since HH:MM] [--wait PATTERN] [--timeout SECONDS]
#   --since HH:MM     only lines from that minute today on, in this Mac's local time (the log
#                     itself is in UTC)
#   --wait PATTERN    copy the log again every 5 s until a line matches (grep -E), then print
#   --timeout S       give up waiting after S seconds (default 150); exit status 1
#
# WB_ATV_UDID names the Apple TV (install.sh uses the same variable). Reading the log does not
# touch the app, so it needs no appletv lock.
set -euo pipefail

udid=${WB_ATV_UDID:?set WB_ATV_UDID to the Apple TV UDID}
bundle=$("$(dirname "$0")/../bundle-id.sh")
since="" pattern="" timeout=150
while [ $# -gt 0 ]; do
    case $1 in
    --since) since=${2:?--since needs HH:MM}; shift 2 ;;
    --wait) pattern=${2:?--wait needs a pattern}; shift 2 ;;
    --timeout) timeout=${2:?--timeout needs seconds}; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

# Lines start with an ISO 8601 UTC timestamp (2026-11-07T21:44:00Z); compare its first 16
# characters with the cutoff in the same form.
cutoff=""
if [ -n "$since" ]; then
    cutoff=$(date -u -r "$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) $since" +%s)" +%Y-%m-%dT%H:%M)
fi

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
deadline=$((SECONDS + timeout))
while :; do
    rm -rf "$dir/diag"
    xcrun devicectl device copy from --device "$udid" \
        --domain-type appDataContainer --domain-identifier "$bundle" \
        --source Library/Caches/Diagnostics --destination "$dir/diag" >/dev/null
    out=$(awk -v t="$cutoff" 't == "" || substr($1, 1, 16) >= t' "$dir/diag/wb.log")
    if [ -z "$pattern" ] || grep -q -E -- "$pattern" <<<"$out"; then
        printf '%s\n' "$out"
        exit 0
    fi
    if [ $SECONDS -ge $deadline ]; then
        printf '%s\n' "$out"
        echo "timed out after ${timeout}s waiting for: $pattern" >&2
        exit 1
    fi
    sleep 5
done
