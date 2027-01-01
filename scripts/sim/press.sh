#!/bin/bash
# One press of the Siri Remote in an Apple TV simulator, as its keyboard key, without a window in front:
#   scripts/sim/press.sh <HID usage> --udid <udid> [--duration <seconds>]
# Keys: 40 Select, 41 Menu, 44 Play/Pause, 79 right, 80 left, 81 down, 82 up (docs/testing.md). Held
# 0.1 s unless --duration says otherwise. Ours instead of axe, whose releases 2.3.0 to 2.4.1 refuse
# Apple TV simulators (docs/bugs/2027-01-01-axe-refuses-tvos-keys.md).
# press.m is built once per version of it, into $WB_WORK_ROOT/bin (or build/bin).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
key="" udid="" hold=0.1
while [ $# -gt 0 ]; do
    case "$1" in
    --udid) udid=${2-}; shift 2 || break ;;
    --duration) hold=${2-}; shift 2 || break ;;
    *) key=$1; shift ;;
    esac
done
if ! [[ "$key" =~ ^[0-9]+$ && -n "$udid" && "$hold" =~ ^[0-9.]+$ ]]; then
    echo "usage: press.sh <HID usage> --udid <udid> [--duration <seconds>]" >&2
    exit 2
fi
bin="${WB_WORK_ROOT:-$here/../../build}/bin"
tool="$bin/press-$(shasum "$here/press.m" | cut -c1-12)"
if [ ! -x "$tool" ]; then
    mkdir -p "$bin"
    xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -framework Foundation -o "$tool.$$" "$here/press.m"
    mv -f "$tool.$$" "$tool"
fi
exec "$tool" "$(xcode-select -p)" "$udid" "$key" "$hold"
