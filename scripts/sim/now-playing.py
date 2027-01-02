#!/usr/bin/env python3
"""What the system's Now Playing gets from the app in a simulator (docs/testing.md, Now Playing).

Launches the app in the simulator with the given launch arguments and page, optionally holds
Play/Pause to open the native player, then reads mediaremoted's log and prints each title it got,
by player: WebKit's (a page's media) or the app's own (AVKit's native player), and whether each
played and became the now playing app. Exit 1 when a title in --forbid shows up, 2 when --expect
does not, 3 with --absent when any player of the app shows up at all.

  scripts/sim/now-playing.py --sim <udid> --url 'http://127.0.0.1:8200/audio?autoplay=1&session=1' \\
      --forbid 'Secret Song' --expect 'Web Browser' -- -WBProfile <id>

Standard library only; run with /usr/bin/python3 -I.
"""

import argparse
import os
import re
import subprocess
import sys
import time
from collections import Counter
from datetime import datetime

# The app's bundle id as this checkout builds it (scripts/bundle-id.sh; README.md, Names).
PRESS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "press.sh")
BUNDLE = subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bundle-id.sh")],
                        capture_output=True, text=True, check=True).stdout.strip()


# A player as mediaremoted names it: a WebKit process for a page's media (the GPU process, or the
# web content process when media plays there), or the app's own process for AVKit's native player,
# each with its pid. WebKit's player is named by its process alone until WebKit sets the app as its
# parent, and a private tab's player never gets one, so both spellings count.
PLAYER = re.compile(
    r"(com\.apple\.WebKit\.[A-Za-z]+(?:/" + re.escape(BUNDLE) + r")?|" + re.escape(BUNDLE) + r") \((\d+)\)")
# RunningBoard's name for a WebKit process the app started, in mediaremoted's log, ending in its pid:
# a WebKit player named by its process alone is the app's only when its pid is one of these.
APP_WEBKIT = re.compile(
    r"xpcservice<com\.apple\.WebKit\.[A-Za-z]+\(\[app<" + re.escape(BUNDLE) + r"[^\n]*?\}:(\d+)")


def app_players(log: str) -> list[tuple[str, str, str]]:
    """(line, process, pid) for every mention of a player of the app in `log`."""
    webkit = set(APP_WEBKIT.findall(log))
    return [(line, name.split("/")[0], pid)
            for line in log.splitlines()
            for name, pid in PLAYER.findall(line)
            if "/" in name or name == BUNDLE or pid in webkit]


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
    parser.add_argument("--absent", action="store_true", help="fail when any player of the app shows up")
    parser.add_argument("--wait", type=float, default=10)
    parser.add_argument("args", nargs="*", help="launch arguments, after --")
    options = parser.parse_args()

    subprocess.run(["xcrun", "simctl", "terminate", options.sim, BUNDLE], capture_output=True)
    # mediaremoted goes on naming the players of earlier launches for a while: only processes
    # this launch made count, so the players (and their pids) seen before it are left out.
    before = {pid for _, _, pid in app_players(mediaremoted(options.sim, "--last", "10m"))}
    start = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    subprocess.run(
        # Suggestions off and no first-launch guide, as every test launch (scripts/test-launch.mts).
        ["xcrun", "simctl", "launch", options.sim, BUNDLE, "-settings.searchSuggestions", "NO", "-WBTestNoRemoteGuide", "YES",
         "-icloud.sync", "NO",
         "-settings.showHints", "NO",
         "-settings.restoreTabs", "NO", *options.args, "-WBOpenURL", options.url],
        capture_output=True, check=True)
    time.sleep(6)
    if options.native:
        subprocess.run([PRESS, "44", "--duration", "1.2", "--udid", options.sim], check=True)
    time.sleep(options.wait)
    log = mediaremoted(options.sim, "--start", start)
    # Per player of this launch: the titles of its items (`item:<id/title/…>`, and the older
    # `playerPath = …; title = …` dumps), whether it ever played, and whether it became the
    # device's now playing app.
    found: dict[str, dict] = {}
    for line, process, pid in app_players(log):
        if pid in before:
            continue
        label = "app (native player)" if process == BUNDLE else f"{process.rsplit('.', 1)[-1]} (page media)"
        entry = found.setdefault(f"{label} pid {pid}", {"titles": Counter(), "playing": False, "active": False})
        entry["titles"].update(t for t in re.findall(r"item:<[^/>]*/([^/>]*)/", line) if t)
        entry["playing"] |= "isPlaying changed to true" in line
        entry["active"] |= "computedNowPlayingClient to" in line
    for _, pid, title in re.findall(
            r'playerPath = "[^"]*?' + PLAYER.pattern + r'[^"]*";\s*\n\s*title = "([^"]*)"', log):
        if pid in before:
            continue
        for key, entry in found.items():
            if key.endswith(f"pid {pid}"):
                entry["titles"][title] += 1
    titles = Counter()
    for key, entry in sorted(found.items()):
        state = ", ".join(word for word, on in (("played", entry["playing"]), ("now playing app", entry["active"])) if on)
        print(f"player {key}: {state or 'never played'}")
        for title, count in sorted(entry["titles"].items()):
            print(f"  {count:3}  {title!r}")
            titles[(key, title)] += count
    if not found:
        print("no player of the app reached Now Playing")
    if options.absent and found:
        print("FAIL  a player of the app reached Now Playing")
        return 3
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
