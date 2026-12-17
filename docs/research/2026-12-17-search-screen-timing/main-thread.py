"""Reads a macOS `sample` report: how many of the main thread's samples waited for events
(`__CFRunLoopServiceMachPort`) and how many did work, and the app's heaviest frames in that work."""

import re
import sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
lines = text.split("Call graph:", 1)[1].split("Total number in stack", 1)[0].splitlines()
start = next(i for i, line in enumerate(lines) if "com.apple.main-thread" in line or "Main Thread" in line)
total = int(re.search(r"(\d+)", lines[start]).group(1))
prefix = " " * (len(lines[start]) - len(lines[start].lstrip())) + "+"
main = []
for line in lines[start + 1 :]:
    if not line.startswith(prefix):
        break
    main.append(line)
waiting = sum(
    int(re.search(r"(\d+)\s", line.lstrip(" +!:|")).group(1)) for line in main if "__CFRunLoopServiceMachPort" in line
)
print(f"main thread: {total} samples, waiting {waiting}, working {total - waiting}")
frames = {}
for line in main:
    match = re.match(r"[\s+!:|]*(\d+)\s+(.+?)\s+\(in Browser(?:\.debug\.dylib)?\)", line)
    if match and "main" not in match.group(2):
        frames[match.group(2)[:110]] = max(frames.get(match.group(2)[:110], 0), int(match.group(1)))
for name, count in sorted(frames.items(), key=lambda item: -item[1])[:10]:
    print(f"{count:6d}  {name}")
