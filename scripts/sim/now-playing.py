#!/usr/bin/env python3
"""What the system's Now Playing gets from the app in a simulator (docs/testing.md, Now Playing).

Launches the app in the simulator with the given launch arguments and page, optionally holds
Play/Pause to open the native player, then reads mediaremoted's log and prints each title it got,
by player: WebKit's (a page's media) or the app's own (AVKit's native player). Exit 1 when a title
in --forbid shows up, 2 when --expect does not.

  scripts/sim/now-playing.py --sim <udid> --url 'http://127.0.0.1:8200/audio?autoplay=1&session=1' \\
      --forbid 'Secret Song' --expect 'Web Browser' -- -WBProfile <id>

Standard library only; run with /usr/bin/python3 -I.
"""

import argparse
import re
import subprocess
import sys
import time
from collections import Counter
from datetime import datetime

BUNDLE = "local.appletvbrowser"


# A player's process as mediaremoted names it: WebKit's GPU process for a page's media, the app's
# own for AVKit's native player, each with its pid.
PATH = re.compile(r"((?:com\.apple\.WebKit\.GPU/)?" + re.escape(BUNDLE) + r" \(\d+\))")


def mediaremoted(sim: str, *window: str) -> str:
    return subprocess.run(
        ["xcrun", "simctl", "spawn", sim, "log", "show", *window, "--predicate", 'process == "mediaremoted"',
         "--info", "--debug"], capture_output=True, text=True, errors="replace").stdout


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sim", required=True)
    parser.add_argument("--url", required=True)
    parser.add_argument("--native", action="store_true", help="hold Play/Pause to open the native player")
    parser.add_argument("--forbid", action="append", default=[], help="a title that must not reach Now Playing")
    parser.add_argument("--expect", action="append", default=[], help="a title that must reach Now Playing")
    parser.add_argument("--wait", type=float, default=10)
    parser.add_argument("args", nargs="*", help="launch arguments, after --")
    options = parser.parse_args()

    subprocess.run(["xcrun", "simctl", "terminate", options.sim, BUNDLE], capture_output=True)
    # mediaremoted goes on naming the players of earlier launches for a while: only processes
    # this launch made count, so the players (and their pids) seen before it are left out.
    before = set(PATH.findall(mediaremoted(options.sim, "--last", "10m")))
    start = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    subprocess.run(
        ["xcrun", "simctl", "launch", options.sim, BUNDLE, "-settings.showHints", "NO",
         "-settings.restoreTabs", "NO", *options.args, "-WBOpenURL", options.url],
        capture_output=True, check=True)
    time.sleep(6)
    if options.native:
        subprocess.run(["axe", "key", "44", "--duration", "1.2", "--udid", options.sim], capture_output=True)
    time.sleep(options.wait)
    log = mediaremoted(options.sim, "--start", start)
    pairs = re.findall(r'playerPath = "[^"]*?' + PATH.pattern + r'[^"]*";\s*\n\s*title = "([^"]*)"', log)
    titles = Counter(
        ("WebKit (page)" if "GPU" in path else "app (native player)", title)
        for path, title in pairs
        if path not in before)
    for (player, title), count in sorted(titles.items()):
        print(f"{count:3}  {player}: {title!r}")
    if not titles:
        print("no title reached Now Playing")
    seen = {title for _, title in titles}
    if any(title in seen for title in options.forbid):
        print("FAIL  a forbidden title reached Now Playing")
        return 1
    if any(title not in seen for title in options.expect):
        print("FAIL  an expected title did not reach Now Playing")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
