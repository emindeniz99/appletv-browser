#!/bin/zsh -f
# The clean-up's screens for one language: the page menu over a Wikipedia page in a private tab,
# the open sidebar beside the toolbar, and with `narrow` the same with twelve private tabs and with
# the narrow sidebar. Run from the checkout, with a claimed simulator and WB_AGENT_REMOTE set as
# docs/localization.md (Seeing a language on screen) says:
#   capture.sh <out-dir> <simulator-udid> <lang> [narrow]
# zsh -f: a zsh that reads ~/.zshenv can put another Bun first (docs/testing.md).
set -u
out=$1/$3; udid=$2; lang=$3; mkdir -p "$out"
wb() { mise run wb -- "$@" 2>&1 | grep -v '^\[wb\]'; }
run() {  # $1 name, the rest launch arguments
  local tag=$1; shift
  timeout 150 mise run wb -- launch --sim "$udid" -- -AppleLanguages "($lang)" -settings.showHints NO \
    -WBTestPrivate YES "$@" >/dev/null 2>&1 || { echo "$lang $tag: launch failed"; return; }
  sleep 7; wb key playpause >/dev/null; sleep 1
  if [ "$tag" = wide ]; then
    wb press toolbar.pageMenu >/dev/null; sleep 1.5
    xcrun simctl io "$udid" screenshot "$out/pagemenu.png" >/dev/null 2>&1; wb ui > "$out/pagemenu.txt"
    wb key menu >/dev/null; sleep 1; wb key playpause >/dev/null; sleep 1
  fi
  wb ui | grep -q 'sidebar.side' || { wb key playpause >/dev/null; sleep 1.2; }
  xcrun simctl io "$udid" screenshot "$out/sidebar-$tag.png" >/dev/null 2>&1; wb ui > "$out/sidebar-$tag.txt"
  ffmpeg -loglevel error -y -i "$out/sidebar-$tag.png" -vf "crop=3000:400:0:0,scale=1500:200" "$out/top-$tag.png"
}
run wide -WBOpenURL https://en.wikipedia.org/wiki/Apple_TV
if [ "${4:-}" = narrow ]; then
  run tabs -WBTestTabs 12
  run narrow -WBTestTabs 12 -settings.designSidebar narrow
fi
ffmpeg -loglevel error -y -i "$out/pagemenu.png" -vf "crop=1500:1760:1160:200,scale=500:587" "$out/pm.png"
echo "$lang done"
