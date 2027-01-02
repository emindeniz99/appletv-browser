#!/usr/bin/env python3
"""Counts the scriptlet rules of public lists that SafariConverterLib reads differently.

  measure.py rules <lists dir> <out.tsv>    writes "<list><TAB><rule>" for every scriptlet rule
  measure.py compare <scl.jsonl> <agtree.jsonl> <ubo.jsonl> [differing.tsv]

The three .jsonl files are the output of adguard-repro, agtree-reference.ts and
ubo-reference.mjs for the .tsv. AdGuard-syntax rules are compared with AGTree's reading,
uBO-syntax rules with uBO's, arguments only (names differ by the `ubo-` prefix and `.js`).
"""
from __future__ import annotations

import json
import pathlib
import sys

ADG = ("#%#//scriptlet(", "#@%#//scriptlet(")
UBO = ("##+js(", "#@#+js(")


def rules(lists: str, out: str) -> None:
    seen = set()
    with open(out, "w", encoding="utf-8") as f:
        for path in sorted(pathlib.Path(lists).glob("*.txt")):
            for line in path.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if line.startswith("!") or "\t" in line or line in seen:
                    continue
                if any(m in line for m in ADG + UBO):
                    seen.add(line)
                    f.write(f"{path.stem}\t{line}\n")


def load(path: str) -> dict:
    out = {}
    for line in open(path, encoding="utf-8"):
        if line.startswith("{"):
            row = json.loads(line)
            out[row["rule"]] = row
    return out


def args(row) -> object:
    """The arguments after the name; None when no scriptlet came out."""
    found = row["scriptlets"]
    if not found or not isinstance(found[0], list):
        return None
    return found[0][1:]


def compare(scl_path: str, agtree_path: str, ubo_path: str, differing: str | None) -> None:
    scl, agtree, ubo = load(scl_path), load(agtree_path), load(ubo_path)
    count = {}
    rows = []

    def add(name: str) -> None:
        count[name] = count.get(name, 0) + 1

    for rule, row in scl.items():
        is_adg = any(m in rule for m in ADG)
        kind = "adg" if is_adg else "ubo"
        add(f"{kind} rules")
        reference = args(agtree[rule]) if is_adg else args(ubo[rule])
        if not is_adg:
            if args(agtree.get(rule, {"scriptlets": []})) == reference:
                add("ubo rules where AGTree and uBO agree")
            else:
                add("ubo rules where AGTree and uBO differ")
        if reference is None:
            add(f"{kind} rules the reference reader rejects")
            continue
        got = args(row)
        if got == reference:
            continue
        add(f"{kind} rules with other arguments")
        if got is None:
            why = "dropped"
        elif is_adg:
            why = "double backslash" if "\\\\" in rule else "other"
        elif len(got) != len(reference):
            why = "split at other commas"
        elif "\\," in rule:
            why = "escaped comma kept as backslash-comma"
        else:
            why = "other"
        add(f"{kind}: {why}")
        rows.append((row["key"], why, rule, json.dumps(got), json.dumps(reference)))

    for name in sorted(count):
        print(f"{count[name]:6d}  {name}")
    if differing:
        with open(differing, "w", encoding="utf-8") as f:
            for row in rows:
                f.write("\t".join(row) + "\n")


if __name__ == "__main__":
    if sys.argv[1] == "rules":
        rules(sys.argv[2], sys.argv[3])
    else:
        compare(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5] if len(sys.argv) > 5 else None)
