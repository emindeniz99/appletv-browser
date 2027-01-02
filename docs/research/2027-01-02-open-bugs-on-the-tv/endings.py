#!/usr/bin/env python3
"""What tvOS's reports of a memory ending (JetsamEvent-*.ips) say: which page process ended, at how many MB and
why, and what the browser's other processes and Instruments' service on the TV (DTServiceHub) held then.

  python3 endings.py <report.ips>...
"""
import json
import pathlib
import sys

for path in sys.argv[1:]:
    text = pathlib.Path(path).read_text()
    report = json.loads(text[text.index("\n"):])
    size = report["memoryStatus"]["pageSize"]
    held = {}
    ended = []
    for process in report["processes"]:
        name, mb = process["name"], round(process["rpages"] * size / 1048576)
        if process.get("reason") and "WebContent" in name:
            ended.append(f"pid {process['pid']} at {mb} MB, {process['reason']}")
        elif name in ("Browser", "com.apple.WebKit.GPU", "DTServiceHub"):
            held[name] = mb
    print(pathlib.Path(path).name, "; page process:", ", ".join(ended) or "none ended", ";", held)
