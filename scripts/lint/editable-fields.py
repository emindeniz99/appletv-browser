"""Fails on a page script that finds editable elements by `contenteditable` being "true", or by
the bare attribute without excluding "false".

`contenteditable` with no value and `contenteditable=plaintext-only` are editable too, and the
click script's `[contenteditable=true]` missed them, so clicking such an element opened no prompt
and the remote could not fill it (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md).
A script asks the element's `isContentEditable`, or selects `PageFunctions.editableSelector`,
`[contenteditable]:not([contenteditable=false i])`. This lint fails, in the app's and the
packages' Swift, on `[contenteditable=true]` (quoted or not), on a comparison of the attribute
with 'true', and on a bare `[contenteditable]` with no `:not([contenteditable=false i])` after
it, which would take an island marked `false` inside an editor for a field.

    python -I scripts/lint/editable-fields.py      (mise run lint:editable)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCES = ("Browser", "TopShelf", "Packages/BrowserCore/Sources")
BUG = "docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md"
PATTERN = re.compile(
    r"contenteditable\s*=\s*\\?[\"']?true\b"
    r"|contenteditable\\?[\"']\s*\)\s*[!=]==?\s*\\?[\"']true"
    r"|\[contenteditable\](?!:not\(\[contenteditable=\\?[\"']?false\\?[\"']?\s+i\]\))",
    re.IGNORECASE,
)


def findings(root: pathlib.Path = ROOT) -> list[str]:
    found = []
    for folder in SOURCES:
        for path in sorted((root / folder).rglob("*.swift")):
            relative = path.relative_to(root).as_posix()
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if line.lstrip().startswith("//"):
                    continue
                if PATTERN.search(line):
                    found.append(
                        f"{relative}:{number}: editable elements found by contenteditable=true miss the bare "
                        f"attribute and plaintext-only, and [contenteditable] alone takes false; use "
                        f"isContentEditable or PageFunctions.editableSelector ({BUG}): {line.strip()}"
                    )
    return found


def main() -> int:
    found = findings()
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
