#!/usr/bin/env python3
"""What Zoom, Text Size and WebKit's CSS options do to three test pages, in a tvOS simulator.

Prints the tables of docs/research/2026-12-22-text-size.md. Each case is one launch of the app with the
choice as a launch argument (nothing is stored) and a -WBPageProbe that measures the page and sends
the numbers to the test server.

Usage: measure.py <sim-udid> <bundle-id> <port>, with the Debug build installed in the simulator and
scripts/test-server.py running on <port>.
"""

import json
import subprocess
import sys
import time
import urllib.request

UDID, BUNDLE, PORT = sys.argv[1:4]
SERVER = f"http://127.0.0.1:{PORT}"

# (page, the text to measure, the box it sits in)
PAGES = [
    ("/article", "article p", "article"),
    ("/narrow", "#column p", "#column"),
    ("/readability", "#s-rem", "#box"),
]
# (name, page zoom, text size, a style the probe adds before it measures)
CASES = [
    ("100%, nothing set", 1, 100, ""),
    ("text-size-adjust 150%", 1, 100, "html,body{-webkit-text-size-adjust:150%!important;text-size-adjust:150%!important}"),
    ("html font-size 150%", 1, 100, "html{font-size:150%!important}"),
    ("Zoom 175% (the default)", 1.75, 100, ""),
    ("Zoom 250%", 2.5, 100, ""),
    ("Zoom 175%, Text Size 150%", 1.75, 150, ""),
]

PROBE = """(function(){var st=document.createElement("style");st.textContent=%s;document.head.appendChild(st);
var e=document.querySelector(%s),b=document.querySelector(%s),r=document.createRange();r.selectNodeContents(e);
var tops={};Array.prototype.forEach.call(r.getClientRects(),function(c){tops[Math.round(c.top)]=1});
var d=document.documentElement;var q={page:%s,width:innerWidth,font:getComputedStyle(e).fontSize,
lines:Object.keys(tops).length,chars:e.textContent.length,box:b.getBoundingClientRect().width,
cut:b.scrollHeight>b.clientHeight+1&&getComputedStyle(b).overflowY==="hidden",wide:d.scrollWidth,high:d.scrollHeight};
fetch("/text-view/report?"+new URLSearchParams(q));return JSON.stringify(q)})()"""


def state(query: str = "") -> dict:
    with urllib.request.urlopen(f"{SERVER}/test-state{query}", timeout=10) as answer:
        return json.load(answer)


def measure(page: str, text: str, box: str, case: tuple[str, float, int, str]) -> dict:
    name, zoom, size, style = case
    state("?reset=1")
    tag = f"{page} {name}"
    probe = PROBE % tuple(json.dumps(value) for value in (style, text, box, tag))
    arguments = [
        "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.searchSuggestions", "NO",
        "-settings.defaultZoom", str(zoom), "-settings.textSize", str(size), "-settings.pageMargins", "fullScreen",
        "-WBOpenURL", SERVER + page, "-WBPageProbe", probe.replace("\n", ""), "-WBPageProbeDelay", "4",
    ]  # fmt: skip
    # On a busy Mac the app has lost the front while it started; a second launch then measures.
    for _ in range(3):
        subprocess.run(
            ["xcrun", "simctl", "launch", "--terminate-running-process", UDID, BUNDLE, *arguments],
            check=True, capture_output=True,
        )  # fmt: skip
        for _ in range(80):
            report = state().get("text-view", {})
            if report.get("page") == tag:
                return report
            time.sleep(0.5)
    raise SystemExit(f"no report for {tag}")


for page, text, box in PAGES:
    print(f"\n`{page}`\n")
    print("| Choice | Text on screen (points) | Characters a line | Box on screen (points) | Page against the screen | Height (screens) |")
    print("| --- | ---: | ---: | ---: | ---: | ---: |")
    points = None
    for case in CASES:
        got = measure(page, text, box, case)
        width = float(got["width"])
        points = points or width  # the first case is at 100%, where a CSS pixel is a point
        scale = points / width
        font = float(got["font"].removesuffix("px")) * scale
        cut = ", text cut off" if got["cut"] == "true" else ""
        print(
            f"| {case[0]} | {font:.0f} | {int(got['chars']) / int(got['lines']):.0f} | {float(got['box']) * scale:.0f}{cut} "
            f"| {float(got['wide']) / width:.0%} | {float(got['high']) * scale / 1080:.1f} |",
            flush=True,
        )
