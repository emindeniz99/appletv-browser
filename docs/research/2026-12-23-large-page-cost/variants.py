#!/usr/bin/env python3
"""Content rule lists for the bare web view, cut from the bundled block lists.

  python3 variants.py <Browser/Resources/Blocklists> <out folder>

Per list: css-<list>.json, only its rules that hide elements by CSS; net-<list>.json, the rest. And
the same lists without the hiding selectors that walk an element's earlier siblings with no more
than a tag or `*` to stop at (SIBLINGS), or without `:has()`, to tell what each kind costs.
"""
import json
import re
import sys
from pathlib import Path

LISTS = ["ads", "annoyances", "badware", "privacy", "privacy-2", "hosts"]


def split(selectors):
    """The selectors of a list, cut at the commas outside brackets."""
    out, depth, quote, start = [], 0, "", 0
    for i, ch in enumerate(selectors):
        if quote:
            quote = "" if ch == quote else quote
        elif ch in "\"'":
            quote = ch
        elif ch in "([":
            depth += 1
        elif ch in ")]":
            depth -= 1
        elif ch == "," and depth == 0:
            out.append(selectors[start:i].strip())
            start = i + 1
    return out + [selectors[start:].strip()]


def plain(selector):
    """The selector with what its brackets hold taken out."""
    return re.sub(r"\[[^\]]*\]|\((?:[^()]|\([^()]*\))*\)", "", selector)


def walks_siblings(selector):
    last = re.split(r"\s*[>+~]\s*|\s+", plain(selector))
    return "~" in plain(selector) and not re.search(r"[.#]", last[-1])


KINDS = {"nosib": walks_siblings, "nohas": lambda s: ":has(" in s}


def without(rules, drop):
    out = []
    for rule in rules:
        if rule["action"]["type"] == "css-display-none":
            kept = [s for s in split(rule["action"]["selector"]) if not drop(s)]
            if not kept:
                continue
            rule = {**rule, "action": {**rule["action"], "selector": ", ".join(kept)}}
        out.append(rule)
    return out


def main():
    source, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    for name in LISTS:
        rules = json.loads((source / f"blocklist-{name}.json").read_text())
        css = [r for r in rules if r["action"]["type"] == "css-display-none"]
        made = {f"css-{name}": css, f"net-{name}": [r for r in rules if r["action"]["type"] != "css-display-none"]}
        for kind, drop in KINDS.items():
            made[f"css-{name}-{kind}"] = without(css, drop)
        for file, part in made.items():
            (out / f"{file}.json").write_text(json.dumps(part, separators=(",", ":")))
        dropped = sorted({s for r in css for s in split(r["action"]["selector"]) if walks_siblings(s)
                          and "if-domain" not in r["trigger"]})
        print(name, {k: len(v) for k, v in made.items()}, "walk siblings, on every site:", dropped)


main()
