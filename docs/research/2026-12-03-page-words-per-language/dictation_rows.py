"""Prints the row of Apple's dictation commands that types ".", from saved copies of the page.

    curl -sL -o de-de.html https://support.apple.com/de-de/guide/mac-help/mh40695/mac
    python -I dictation_rows.py de-de.html ...

The page is "Commands for dictating text on Mac" in each language (en-us has no language in its
address). A row whose result is "." or "。" is printed with the spoken words as the page lists them.
On 2026-12-03 the Dutch and Russian pages listed the English words. Standard library only.
"""

import html
import re
import sys

for path in sys.argv[1:]:
    text = open(path, encoding="utf-8").read()
    found = []
    for row in re.findall(r"<tr[^>]*>(.*?)</tr>", text, re.S):
        cells = [html.unescape(re.sub(r"<[^>]+>", "", c)).strip()
                 for c in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.S)]
        if len(cells) >= 2 and cells[-1] in (".", "。"):
            found.append(" | ".join(cells))
    print(path.rsplit("/", 1)[-1], found)
