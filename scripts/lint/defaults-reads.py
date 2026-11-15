"""Fails on a setting read with `object(forKey:) as? Int` (or Bool, Double).

A launch argument (`-icloud.sync NO`, `-profiles.lockAfter 60`) reaches UserDefaults as a string, so
`as? Bool` and `as? Int` read it as nothing and the setting's default wins: iCloud sync stayed on
under `-icloud.sync NO`, and Lock After and the store formats missed a number given at launch.
Read them with `optionalBool(forKey:)` and `optionalInt(forKey:)` (BrowserStore, DefaultsBool.swift),
which understand both, or parse the `Any?` yourself as `SiteZooms.defaultPageZoom(stored:)` does.

    python -I scripts/lint/defaults-reads.py      (mise run lint:defaults-reads)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SHAPE = re.compile(r"\bobject\(forKey:[^()]*(?:\([^()]*\))?[^()]*\)\)?\s*as\?\s*(Int|Bool|Double|Float|TimeInterval)\b")


def findings(text: str) -> list[int]:
    """The line numbers of the reads, comments left out."""
    return [
        number
        for number, line in enumerate(text.splitlines(), 1)
        if SHAPE.search(line.split("//", 1)[0])
    ]


def main() -> int:
    found = []
    for folder in ("Browser", "TopShelf", "Packages/BrowserCore/Sources"):
        for path in sorted((ROOT / folder).rglob("*.swift")):
            for number in findings(path.read_text(encoding="utf-8")):
                found.append((path, number))
    for path, number in found:
        print(
            f"{path.relative_to(ROOT)}:{number}: `object(forKey:) as?` misses a launch argument's string; "
            "use optionalInt(forKey:) or optionalBool(forKey:) (scripts/lint/defaults-reads.py)"
        )
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
