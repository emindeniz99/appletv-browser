#!/usr/bin/env python3
"""The UI test classes and how many tests each has, read from BrowserUITests/.

  classes.py count <Class>     its number of tests, extensions in other files included
  classes.py names             the full check's classes, one a line
  classes.py jobs              the full check's classes, one job a line for ui:only, the longest
                               first; a class longer than 10 minutes in several jobs of its tests
  classes.py seconds <log>...  the measured seconds of each class, for seconds.txt

Each simulator of the full check takes the next job when it is done with one, so none waits for the
others at the end. Until 2027-01-02 the classes were split in two parts of as many tests each, and one
simulator worked 9 minutes longer. How long a class takes is in seconds.txt, and only the order and the
size of the jobs come from it: a class it does not name counts 25 s a test.

ui:only bounds a class's run by its number of tests. A fixed bound does not grow with a class: on
2026-12-23 PlaybackHardening had 124 tests, and 2700 s ended it with 28 of them never run.

The scripts run it with the system's Python (3.9).
"""

import math
import re
import sys
from pathlib import Path

here = Path(__file__).resolve().parent

# The monkey is a long random run of its own, RemotePresses needs the Apple TV's presses, and
# ReadmeScreenshots checks nothing and only takes pictures.
LEFT_OUT = {"Monkey", "RemotePresses", "ReadmeScreenshots"}

DECLARATION = re.compile(r"^(?:\w+ )*(class|extension) (\w+)\b([^{]*)", re.MULTILINE)
# A job's length, in seconds: a longer class is split.
LONGEST = 600
UNMEASURED = 25

# XCTest runs what takes nothing and returns nothing: `func testState() -> [String: Any]` is a helper.
TEST = re.compile(r"^\s+(?:@\w+ )*(?:nonisolated )?func (test\w*)\(\)(?![^{\n]*->)", re.MULTILINE)
TIME = re.compile(r"^Test Case '-\[BrowserUITests\.(\w+) \w+\]' (?:passed|failed|skipped) \(([\d.]+) s", re.MULTILINE)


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
    folder = here.parents[1] / "BrowserUITests"
    return [path.read_text() for path in sorted(folder.glob("*.swift"))]


def measured(text: str) -> dict[str, int]:
    """seconds.txt: `<Class> <seconds>` a line."""
    lines = [line.split() for line in text.splitlines() if line.strip() and not line.startswith("#")]
    return {name: int(seconds) for name, seconds in lines}


def jobs(tests: dict[str, list[str]], seconds: dict[str, int]) -> list[list[str]]:
    """Names for ui:only. Every test is in one job: a whole class, or the tests of a part of it."""
    found: list[tuple[float, list[str]]] = []
    for name, own in sorted(tests.items()):
        length = seconds.get(name, UNMEASURED * len(own))
        parts = min(len(own), math.ceil(length / LONGEST))
        if parts <= 1:
            found.append((length, [name]))
        else:
            found += [(length / parts, [f"{name}/{test}" for test in own[part::parts]]) for part in range(parts)]
    return [job for _, job in sorted(found, key=lambda job: -job[0])]


def times(logs: list[str]) -> dict[str, int]:
    """Seconds of test time of each class in the full check's logs."""
    total: dict[str, float] = {}
    for log in logs:
        for name, seconds in TIME.findall(log):
            total[name] = total.get(name, 0) + float(seconds)
    return {name: round(seconds) for name, seconds in sorted(total.items(), key=lambda pair: -pair[1])}


def main(arguments: list[str]) -> int:
    declarations = declared(repository())
    tests = {name: len(own) for name, own in declarations.items()}
    run = {name: own for name, own in declarations.items() if name not in LEFT_OUT}
    if len(arguments) == 2 and arguments[0] == "count":
        if arguments[1] not in tests:
            print(f"no UI test class {arguments[1]} in BrowserUITests/", file=sys.stderr)
            return 1
        print(tests[arguments[1]])
    elif arguments == ["names"]:
        print("\n".join(sorted(run)))
    elif arguments == ["jobs"]:
        print("\n".join(" ".join(job) for job in jobs(run, measured((here / "seconds.txt").read_text()))))
    elif len(arguments) >= 2 and arguments[0] == "seconds":
        for name, seconds in times([Path(log).read_text(errors="replace") for log in arguments[1:]]).items():
            print(name, seconds)
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
