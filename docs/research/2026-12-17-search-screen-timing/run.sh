#!/bin/zsh
# How long the search screen takes to draw after Select on the address field, during a first
# launch's block list compile (fresh) or with the lists already compiled (warm), and what the app's
# main thread does meanwhile (docs/bugs/2026-12-17-search-screen-blank-at-first-launch.md).
#
#   run.sh <sim-udid> <path/to/Browser.app> <out-dir> fresh|warm [sample]
#
# fresh uninstalls and installs the app first; warm relaunches it (let a first launch finish its
# lists before, about two minutes: the log's last "Block lists ready" line). 20 s after the
# launch it presses Up (the toolbar's address field) and Select, then screenshots for 6 s, naming
# each by its milliseconds since Select. With `sample` it also samples the app for 3 s from the
# Select (1 ms interval). Prints each shot's share of bright pixels (0 is the blank screen, about
# 0.09 the drawn search screen), and the main thread's waiting and working samples.
set -u
udid=$1 app=$2 out=$3 mode=$4 sampling=${5:-}
here=${0:A:h}
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
mkdir -p "$out"
xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1
if [[ $mode == fresh ]]; then
  xcrun simctl uninstall "$udid" "$bundle"
  xcrun simctl install "$udid" "$app"
fi
xcrun simctl launch "$udid" "$bundle" >/dev/null
sleep 20
echo "load $(sysctl -n vm.loadavg)"
pid=$(pgrep -f "$udid/data/Containers/Bundle/Application/.*/Browser.app/Browser" | head -1)
axe key 82 --udid "$udid" >/dev/null 2>&1
sleep 1.2
t0=$(python3 -c 'import time; print(time.time())')
axe key 40 --udid "$udid" >/dev/null 2>&1
[[ $sampling == sample ]] && sample "$pid" 3 -file "$out/sample.txt" >/dev/null 2>&1 &
end=$(python3 -c "print($t0 + 6)")
while true; do
  now=$(python3 -c 'import time; print(time.time())')
  (( now > end )) && break
  ms=$(python3 -c "print(int(($now - $t0) * 1000))")
  xcrun simctl io "$udid" screenshot --type=png "$out/shot-$(printf %05d $ms).png" >/dev/null 2>&1
done
wait
log=$(xcrun simctl get_app_container "$udid" "$bundle" data)/Library/Caches/Diagnostics/wb.log
grep -E 'Converting block list group|Block lists ready|from the store' "$log" | tail -3
uv run --with pillow python "$here/shots.py" "$out"
[[ -f $out/sample.txt ]] && python3 "$here/main-thread.py" "$out/sample.txt"
