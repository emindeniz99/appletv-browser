"""Counts the compiled block rules that a list's $popup rule may have become.

AdGuard's converter turns $popup into resource-type "document" with no load-context, and WebKit
counts a frame's page as a document too (AdguardTeam/SafariConverterLib issue 125). Reads the
bundled lists (`mise run setup` puts them there) and changes nothing:

    mise exec -- python -I docs/research/2027-01-02-news-checks/popup-rules.py
"""

import json
from collections import Counter
from pathlib import Path

LISTS = Path(__file__).resolve().parents[3] / "Browser/Resources/Blocklists"

total = Counter()
for path in sorted(LISTS.glob("blocklist-*.json")):
    if "catalog" in path.name or "manifest" in path.name:
        continue
    rules = json.loads(path.read_text())
    count = Counter()
    for rule in rules:
        trigger = rule["trigger"]
        if rule["action"]["type"] != "block" or trigger.get("resource-type") != ["document"]:
            continue
        context = trigger.get("load-context")
        kind = "any frame" if context is None else "+".join(sorted(context))
        if trigger.get("if-domain") or trigger.get("if-top-url") or trigger.get("if-frame-url"):
            kind += ", named sites"
        count[kind] += 1
    total += count
    print(f"{path.name}: {len(rules)} rules, document only: {dict(count)}")
print("all:", dict(total))
