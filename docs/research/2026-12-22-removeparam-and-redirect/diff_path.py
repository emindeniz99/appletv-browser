"""What `! Diff-Path:` would save: python3 -I diff_path.py <old-lists-dir>

For each list text (an earlier build's work folder) with a Diff-Path header, follows its patches to
the newest version and adds up what they cost to fetch, next to fetching the whole list again, both
as sent (gzip where the server offers it). Fetches from the list's own server only. Our own code.
"""

import gzip
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://filters.adtidy.org/extension/safari/filters/"


def fetch(url):
    request = urllib.request.Request(url, headers={"Accept-Encoding": "gzip"})
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read()
        text = gzip.decompress(body) if response.headers.get("Content-Encoding") == "gzip" else body
        return len(body), text.decode("utf-8")


for path in sorted(pathlib.Path(sys.argv[1]).glob("adguard-*.txt")):
    found = re.search(r"^! Diff-Path: (\S+)", path.read_text(encoding="utf-8"), re.M)
    if not found:
        continue
    identifier = path.stem.removeprefix("adguard-")
    whole, _ = fetch(f"{BASE}{identifier}_optimized.txt")
    patch, requests, size = found.group(1), 0, 0
    while patch and requests < 400:
        try:
            sent, text = fetch(urllib.parse.urljoin(BASE, patch))
        except urllib.error.HTTPError as error:
            print(f"  {path.stem}: chain ends with HTTP {error.code}")
            break
        requests, size = requests + 1, size + sent
        following = re.findall(r"^! Diff-Path: (\S+)", text, re.M)
        patch = following[0] if following and following[0] != patch else None
    print(f"{path.stem}: whole list {whole / 1024:.0f} KB; {requests} patches, {size / 1024:.1f} KB")
