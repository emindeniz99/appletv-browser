#!/usr/bin/env python3
"""What tvOS's report of a memory ending (JetsamEvent-*.ips) says of the app's processes, on one line:

  j <page: most> <page: at the ending> <GPU process: most> <app: most> <network process: most> <where the page that grew ended>

in megabytes. "Most" is lifetimeMax, the most a process ever held, which the kernel keeps itself: no sampling
misses it. The page is the web content process that did not end and held the most.

  python3 ending.py <report.ips>
"""
import json
import sys

text = open(sys.argv[1]).read()
report = json.loads(text[text.index("\n"):])
size = report["memoryStatus"]["pageSize"]


def mb(pages):
    return round(pages * size / 1048576)


most = {"Browser": 0, "com.apple.WebKit.GPU": 0, "com.apple.WebKit.Networking": 0}
pages, ended = [], 0
for process in report["processes"]:
    name = process["name"]
    if name in most:
        most[name] = max(most[name], mb(process["lifetimeMax"]))
    elif name.startswith("com.apple.WebKit.WebContent"):
        if process.get("reason"):
            ended = mb(process["rpages"])
        else:
            pages.append((mb(process["lifetimeMax"]), mb(process["rpages"])))
page = max(pages, default=(0, 0))
print("j", *page, most["com.apple.WebKit.GPU"], most["Browser"], most["com.apple.WebKit.Networking"], ended, sep="\t")
