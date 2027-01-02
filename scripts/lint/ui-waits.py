"""Fails on a UI test that waits with XCTest's own predicate expectation (BrowserUITests/Waits.swift).

`XCTNSPredicateExpectation` and `expectation(for:evaluatedWith:)` look for the first time after a full
second, also when what they wait for is already there. With `waitForExistence` and
`waitForNonExistence`, which Waits.swift replaces by name, that cost the full check about 20 minutes
(2027-01-02). `PredicateExpectation(predicate:object:)` is the same for a waiter and looks at once.

    python -I scripts/lint/ui-waits.py      (mise run lint:ui-waits)
"""

import pathlib
import re
import sys

FOLDER = pathlib.Path(__file__).resolve().parents[2] / "BrowserUITests"
SLOW = re.compile(r"\bXCTNSPredicateExpectation\(|\bexpectation\(\s*for:")


def findings(name: str, text: str) -> list[str]:
    """`file:line: why` for each slow wait outside a comment."""
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        if SLOW.search(line.split("//", 1)[0]):
            found.append(f"{name}:{number}: looks only after a second: use PredicateExpectation(predicate:object:)")
    return found


def main() -> int:
    found = [line for path in sorted(FOLDER.glob("*.swift")) for line in findings(path.name, path.read_text())]
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
