#!/usr/bin/env python3
"""Send a Siri or Control Center media command in a simulator (docs/testing.md, Media commands).

Siri cannot be driven in the simulator, but the MediaRemote commands it sends can: this builds
scripts/sim/media-command.c for the tvOS simulator (once, into build/media-command/) and runs it
there with `simctl spawn`. By default the command goes to WebKit's Now Playing player, the one a
page's media publishes; `--now-playing` sends it to whatever mediaremoted takes as the now playing
app instead. `commands` prints the commands WebKit's player last told mediaremoted it supports.

  scripts/sim/media-command.py --sim <udid> skip-forward 30
  scripts/sim/media-command.py --sim <udid> skip-backward 10
  scripts/sim/media-command.py --sim <udid> seek 300
  scripts/sim/media-command.py --sim <udid> play|pause|toggle
  scripts/sim/media-command.py --sim <udid> commands

Standard library only; run with /usr/bin/python3 -I.
"""

import argparse
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SOURCE = os.path.join(HERE, "media-command.c")
BINARY = os.path.join(ROOT, "build", "media-command", "media-command")
ENTITLEMENTS = os.path.join(ROOT, "build", "media-command", "entitlements.plist")
BUNDLE = subprocess.run([os.path.join(HERE, "..", "bundle-id.sh")],
                        capture_output=True, text=True, check=True).stdout.strip()
# WebKit's player of a page's media, as mediaremoted knows it (engine.md, Page media).
WEBKIT_PLAYER = "com.apple.WebKit.GPU"

# MRMediaRemoteCommand values (WebKit's PAL/pal/spi/mac/MediaRemoteSPI.h).
COMMANDS = {"play": 0, "pause": 1, "toggle": 2, "skip-forward": 17, "skip-backward": 18, "seek": 24}
# The option each command's number is: a skip's interval, a seek's position.
OPTION = {"skip-forward": "skip", "skip-backward": "skip", "seek": "position"}


def build() -> None:
    if os.path.exists(BINARY) and os.path.getmtime(BINARY) >= os.path.getmtime(SOURCE):
        return
    os.makedirs(os.path.dirname(BINARY), exist_ok=True)
    with open(ENTITLEMENTS, "w") as file:
        file.write('<?xml version="1.0" encoding="UTF-8"?>\n'
                   '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                   '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
                   '<plist version="1.0"><dict>\n'
                   "<key>com.apple.mediaremote.send-commands</key><true/>\n"
                   "</dict></plist>\n")
    sdk = subprocess.run(["xcrun", "--sdk", "appletvsimulator", "--show-sdk-path"],
                         capture_output=True, text=True, check=True).stdout.strip()
    # The entitlement goes in as the simulator's simulated entitlements: a code signature that
    # carries it makes simctl spawn refuse the binary ("Security policy issue").
    subprocess.run(["xcrun", "--sdk", "appletvsimulator", "clang", "-target", "arm64-apple-tvos27.0-simulator",
                    "-isysroot", sdk, "-fblocks", "-framework", "CoreFoundation",
                    "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__entitlements",
                    "-Xlinker", ENTITLEMENTS, "-o", BINARY, SOURCE], check=True)
    subprocess.run(["codesign", "-s", "-", "-f", BINARY], capture_output=True, check=True)


def supported(sim: str) -> int:
    """The commands WebKit's player of this app last set, from mediaremoted's log."""
    log = subprocess.run(
        ["xcrun", "simctl", "spawn", sim, "log", "show", "--last", "30m", "--style", "compact", "--predicate",
         f'process == "mediaremoted" AND eventMessage CONTAINS "supportedCommands" '
         f'AND eventMessage CONTAINS "{WEBKIT_PLAYER}/{BUNDLE}"'],
        capture_output=True, text=True, errors="replace").stdout
    blocks = log.split("setting supportedCommands to")
    if len(blocks) < 2:
        print("no supported commands from WebKit's player in the last 30 minutes")
        return 1
    last = blocks[-1].split("\n)>", 1)[0]
    for name, options in re.findall(r"MRCommandInfo: 0x[0-9a-f]+, (\w+), enabled = 1, options = ([^>]*)", last):
        interval = re.search(r"SkipInterval\s*=\s*\(\s*([\d.]+)", options.replace("\\134n", " "))
        print(name + (f" (interval {interval.group(1)} s)" if interval else ""))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sim", required=True)
    parser.add_argument("--now-playing", action="store_true",
                        help="send to the now playing app, as a sender that names no player does")
    parser.add_argument("command", choices=[*COMMANDS, "commands"])
    parser.add_argument("seconds", nargs="?", type=float)
    options = parser.parse_args()
    if options.command == "commands":
        return supported(options.sim)
    if options.command == "seek" and options.seconds is None:
        parser.error("seek needs the position in seconds")
    build()
    arguments = [str(COMMANDS[options.command])]
    if options.seconds is not None and options.command in OPTION:
        arguments += [OPTION[options.command], str(options.seconds)]
    target = "now-playing" if options.now_playing else WEBKIT_PLAYER
    return subprocess.run(["xcrun", "simctl", "spawn", options.sim, BINARY, target, *arguments]).returncode


if __name__ == "__main__":
    sys.exit(main())
