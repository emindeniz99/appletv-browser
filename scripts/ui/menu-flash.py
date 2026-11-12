#!/usr/bin/env python3
"""Records the menu in a simulator while focus moves, and fails on a frame where buttons
that do not have focus show as white tiles.

Two glitches this catches (docs/bugs/2026-11-08-menu-flash.md, "Menu buttons flashed white"):

- a row whose other buttons light up white for a moment as focus moves (more than two bright
  tiles in one frame: the button losing focus and the one gaining it are the only ones that
  may be light);
- a blank white tile: a light button with no dark label on it, the button focus just left
  when its label turned white before its glass did.

Both are found on the video alone, without the buttons' positions, so the menu may scroll.

usage: python3 -I scripts/ui/menu-flash.py <sim-udid> [--page URL] [--out DIR] [--keep]

Needs the app installed in that simulator, axe, ffmpeg and ffprobe, and the test server
(`mise run test-server -- --port 8200`). Standard library only.
"""

import argparse
import os
import shutil
import signal
import subprocess
import sys
import time
import urllib.request

# The app's bundle id as this checkout builds it (scripts/bundle-id.sh; README.md, Names).
BUNDLE = subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bundle-id.sh")],
                        capture_output=True, text=True, check=True).stdout.strip()
# axe keycodes for the Siri Remote (docs/testing.md).
SELECT_PLAY, RIGHT, LEFT, DOWN, UP = 44, 79, 80, 81, 82
# Frames are scaled to 480 x 270, 4 points a pixel.
W, H, SCALE = 480, 270, 4
BRIGHT = 170
# The focused glass is about 204 in the simulator's recording.
WHITE = 190


def key(udid, code, pause, hold=None):
    cmd = ["axe", "key", str(code), "--udid", udid] + (["--duration", str(hold)] if hold else [])
    subprocess.run(cmd, check=True, capture_output=True)
    time.sleep(pause)


def presses(udid):
    """The sequences that showed both glitches on 2026-11-08: quick sweeps along PAGE and
    LIBRARY after a pause, and Up through the rows while the menu scrolls."""
    for _ in range(3):  # address bar, TABS, GO, PAGE
        key(udid, DOWN, 0.6)
    for row in ("PAGE", "LIBRARY"):
        for _ in range(3):
            for code in (RIGHT, LEFT):
                for _ in range(5):
                    key(udid, code, 0.15)
                time.sleep(0.5)
        if row == "PAGE":
            key(udid, DOWN, 0.6)
    for _ in range(2):
        for _ in range(3):
            key(udid, DOWN, 0.4)
        for _ in range(6):
            key(udid, UP, 0.25)


def tiles(frame):
    """Bright blobs the size of a menu button (wider than 120 and narrower than 200 points,
    so the tab thumbnail and the address bar are left out), each with its glass's brightness
    and the share of pixels inside it that stand out from the glass, which is its label."""
    seen = bytearray(W * H)
    found = []
    for start in range(W * H):
        if frame[start] <= BRIGHT or seen[start]:
            continue
        stack, seen[start] = [start], 1
        x0 = x1 = start % W
        y0 = y1 = start // W
        area = 0
        while stack:
            i = stack.pop()
            area += 1
            x, y = i % W, i // W
            x0, x1, y0, y1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y)
            for j in (i - 1, i + 1, i - W, i + W):
                if 0 <= j < W * H and not seen[j] and frame[j] > BRIGHT and abs(j % W - x) <= 1:
                    seen[j] = 1
                    stack.append(j)
        width, height = (x1 - x0) * SCALE, (y1 - y0) * SCALE
        if area < 400 or not 120 <= width < 200 or height < 72:
            continue
        inner = [frame[y * W + x] for y in range(y0 + 2, y1 - 1) for x in range(x0 + 2, x1 - 1)]
        glass = sorted(inner)[len(inner) // 2] if inner else 0
        label = sum(1 for p in inner if abs(p - glass) > 45) / max(len(inner), 1)
        found.append((x0 * SCALE, y0 * SCALE, glass, label))
    return found


def analyse(video):
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "frame=pts_time",
         "-of", "csv=p=0", video], capture_output=True, text=True, check=True)
    times = [float(t.strip(",")) for t in probe.stdout.split() if t.strip(",")]
    ffmpeg = subprocess.Popen(
        ["ffmpeg", "-v", "quiet", "-i", video, "-vf", f"scale={W}:{H},format=gray",
         "-fps_mode", "passthrough", "-f", "rawvideo", "-"], stdout=subprocess.PIPE)
    findings, count = [], 0
    while True:
        frame = ffmpeg.stdout.read(W * H)
        if len(frame) < W * H:
            break
        found = tiles(frame)
        at = times[count] if count < len(times) else -1
        if len(found) > 2:
            findings.append(f"frame {count} at {at:.3f} s: {len(found)} light buttons "
                            + " ".join(f"@{x},{y}" for x, y, *_ in found))
        for x, y, glass, label in found:
            # White glass only: a switch fading to its accent passes a light tint for a frame.
            if glass >= WHITE and label < 0.01:
                findings.append(f"frame {count} at {at:.3f} s: blank white button @{x},{y}")
        count += 1
    ffmpeg.wait()
    return count, findings


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("udid")
    parser.add_argument("--page", default="http://127.0.0.1:8200/find")
    parser.add_argument("--out", default=os.path.join(os.environ.get("WB_WORK_ROOT", "build"), "menu-flash"))
    parser.add_argument("--keep", action="store_true", help="keep the video when nothing is found")
    args = parser.parse_args()
    for tool in ("axe", "ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            sys.exit(f"{tool} is not on PATH (docs/testing.md, Tools)")
    try:
        urllib.request.urlopen(args.page, timeout=3).read()
    except OSError as error:
        sys.exit(f"No test server answers at {args.page} ({error}): mise run test-server -- --port 8200")
    os.makedirs(args.out, exist_ok=True)
    video = os.path.join(args.out, f"menu-flash-{time.strftime('%Y%m%d-%H%M%S')}.mp4")

    subprocess.run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], capture_output=True)
    subprocess.run(
        ["xcrun", "simctl", "launch", args.udid, BUNDLE, "-settings.showHints", "NO",
         "-settings.restoreTabs", "NO", "-WBOpenURL", args.page], check=True, capture_output=True)
    time.sleep(5)
    key(args.udid, SELECT_PLAY, 1.5, hold=0.15)  # Play/Pause opens the menu
    recorder = subprocess.Popen(
        ["xcrun", "simctl", "io", args.udid, "recordVideo", "--codec", "h264", "--force", video],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(2)
    try:
        presses(args.udid)
        time.sleep(1)
    finally:
        recorder.send_signal(signal.SIGINT)
        recorder.wait(timeout=30)

    count, findings = analyse(video)
    for line in findings:
        print(line)
    if findings:
        print(f"FAIL: {len(findings)} findings in {count} frames; video: {video}")
        sys.exit(1)
    print(f"ok: {count} frames, no button flashed white")
    if not args.keep:
        os.remove(video)


if __name__ == "__main__":
    main()
