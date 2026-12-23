#!/usr/bin/env python3
"""The UI test classes and how many tests each has, read from BrowserUITests/.

  classes.py count <Class>     its number of tests, extensions in other files included
  classes.py share <n> <i>     part i (from 0) of the full check's classes, split in n parts with
                               about as many tests each: the largest class first, each to the part
                               with the fewest tests so far

The full check runs one part in each simulator, and ui:only bounds a class's run by its number of
tests. A fixed bound does not grow with a class: on 2026-12-23 PlaybackHardening had 124 tests, and
2700 s ended it with 28 of them never run.

The scripts run it with the system's Python (3.9).
"""

import re
import sys
from pathlib import Path

# The monkey is a long random run of its own, RemotePresses needs the Apple TV's presses, and
# ReadmeScreenshots checks nothing and only takes pictures.
LEFT_OUT = {"Monkey", "RemotePresses", "ReadmeScreenshots"}

DECLARATION = re.compile(r"^(?:\w+ )*(class|extension) (\w+)\b([^{]*)", re.MULTILINE)
# XCTest runs what takes nothing and returns nothing: `func testState() -> [String: Any]` is a helper.
TEST = re.compile(r"^\s+(?:@\w+ )*(?:nonisolated )?func (test\w*)\(\)(?![^{\n]*->)", re.MULTILINE)


def declared(texts: list[str]) -> dict[str, list[str]]:
    """Tests of each XCTestCase class. A test belongs to the class or extension declared before it."""
    found: dict[str, list[str]] = {}
    classes = set()
    for text in texts:
        marks = list(DECLARATION.finditer(text))
        for mark, after in zip(marks, [*marks[1:], None]):
            kind, name, rest = mark.groups()
            if kind == "class" and "XCTestCase" in rest:
                classes.add(name)
            body = text[mark.end() : after.start() if after else len(text)]
            found[name] = found.get(name, []) + TEST.findall(body)
    return {name: found[name] for name in classes}


def counts(texts: list[str]) -> dict[str, int]:
    return {name: len(tests) for name, tests in declared(texts).items()}


def repository() -> list[str]:
    folder = Path(__file__).resolve().parents[2] / "BrowserUITests"
    return [path.read_text() for path in sorted(folder.glob("*.swift"))]


def shares(tests: dict[str, int], parts: int) -> list[list[str]]:
    split: list[list[str]] = [[] for _ in range(parts)]
    total = [0] * parts
    for name in sorted(tests, key=lambda name: (-tests[name], name)):
        least = total.index(min(total))
        split[least].append(name)
        total[least] += tests[name]
    return split


def main(arguments: list[str]) -> int:
    tests = counts(repository())
    if len(arguments) == 2 and arguments[0] == "count":
        if arguments[1] not in tests:
            print(f"no UI test class {arguments[1]} in BrowserUITests/", file=sys.stderr)
            return 1
        print(tests[arguments[1]])
    elif len(arguments) == 3 and arguments[0] == "share" and 0 <= int(arguments[2]) < int(arguments[1]):
        run = {name: count for name, count in tests.items() if name not in LEFT_OUT}
        print("\n".join(shares(run, int(arguments[1]))[int(arguments[2])]))
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
