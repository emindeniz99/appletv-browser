"""Git merge driver for String Catalogs (*.xcstrings): a three-way merge of the JSON, key by key.

Two branches that each add a string usually touch neighbouring lines of the sorted catalog, and
git's line merge calls that a conflict. Here each string, and inside it each language and field,
merges on its own: a side's change wins over the base, and only a value both sides changed
differently is a conflict. The result is written the way Xcode writes the file (keys sorted,
two-space indent, " : "), so a clean merge leaves no formatting diff.

Wiring (docs/testing.md, String Catalog merges): .gitattributes gives *.xcstrings
`merge=xcstrings`, and git runs
    /usr/bin/python3 -I scripts/git/merge-xcstrings.py %O %A %B %P
once `merge.xcstrings.driver` is set to that. Without the setting git falls back to its line merge.

Exit status 0: merged, written to the %A file. 1: conflicts; %A holds the merge with our side's
value for each conflicting entry, and stderr names them, so git stops for a hand resolution.
Standard library only; runs on /usr/bin/python3 (3.9).
"""

import json
import sys

MISSING = object()


def merge(base, ours, theirs, path, conflicts):
    """Three-way merge of one JSON value; returns the merged value or MISSING (deleted)."""
    if ours == theirs:
        return ours
    if ours == base:
        return theirs
    if theirs == base:
        return ours
    if isinstance(ours, dict) and isinstance(theirs, dict):
        base_dict = base if isinstance(base, dict) else {}
        merged = {}
        for key in sorted(set(base_dict) | set(ours) | set(theirs)):
            value = merge(
                base_dict.get(key, MISSING), ours.get(key, MISSING), theirs.get(key, MISSING),
                path + [key], conflicts)
            if value is not MISSING:
                merged[key] = value
        return merged
    conflicts.append(path)
    return ours


def dump(value):
    return json.dumps(value, indent=2, separators=(",", " : "), ensure_ascii=False, sort_keys=True) + "\n"


def main(argv):
    if len(argv) < 4:
        print("usage: merge-xcstrings.py <base> <ours> <theirs> [<path>]", file=sys.stderr)
        return 2
    base_path, ours_path, theirs_path = argv[1:4]
    name = argv[4] if len(argv) > 4 else ours_path
    try:
        docs = []
        for p in (base_path, ours_path, theirs_path):
            with open(p, encoding="utf-8") as f:
                text = f.read()
            docs.append(json.loads(text) if text.strip() else {})
    except ValueError as error:
        print(f"merge-xcstrings: {name}: not JSON ({error}); leaving it to git", file=sys.stderr)
        return 1
    conflicts = []
    merged = merge(docs[0], docs[1], docs[2], [], conflicts)
    with open(ours_path, "w", encoding="utf-8") as f:
        f.write(dump({} if merged is MISSING else merged))
    for path in conflicts:
        print(f"merge-xcstrings: {name}: both sides changed {' > '.join(path) or 'the file'}", file=sys.stderr)
    return 1 if conflicts else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
