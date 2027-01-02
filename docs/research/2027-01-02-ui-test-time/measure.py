#!/usr/bin/env python3
"""Where the UI tests' seconds go, from xcodebuild's own log of a run (docs/research/2027-01-02-ui-test-time.md).

  python -I measure.py [--tests <Class>] <ui-tests.log>...

XCTest prints a line with its time for each thing it does (`t =  6.60s Checking existence of …`). The time
to the next line counts for the line before it, so a sleep counts for the press or the look it follows:

  launch   ending the old app, starting the new one, XCTest's automation session
  idle     from there to the test's first look: XCTest waits for the app to be idle, and what the test does
           with no XCTest line (a request to the test server, a sleep) is in it too
  wait     XCTest's waits for an element or a predicate, which look for the first time after a second
  press    a press (0.2 s) and the pause after it
  look     a look at the screen and the pause after it, such as a loop that waits for the film to play on
"""

import collections
import re
import sys
from pathlib import Path

CASE = re.compile(r"Test Case '-\[BrowserUITests\.(\w+) (\w+)\]' (started|passed|failed|skipped)(?: \(([\d.]+) sec)?")
STEP = re.compile(r"^ +t = +([\d.]+)s +(.*)")
KINDS = ["launch", "idle", "wait", "press", "look", "other"]


def kind(step: str) -> str:
    if step.startswith("Pressing"):
        return "press"
    if step.startswith("Waiting") or "Expect predicate" in step:
        return "wait"
    if step.startswith("Wait for") and "idle" in step:
        return "idle"
    if step.startswith(("Launch", "Open ", "Terminate", "Setting up", "Start Test", "Set Up")):
        return "launch"
    return "look" if step.startswith(("Checking existence", "Find")) else "other"


def read(text: str):
    """(class, test, seconds, seconds by kind, launches, presses) of each test."""
    steps: list[tuple[float, str]] = []
    for line in text.splitlines():
        if case := CASE.search(line):
            if case[3] == "started":
                steps = []
                continue
            total = float(case[4] or 0)
            spent: collections.Counter[str] = collections.Counter()
            for (at, step), (after, _) in zip(steps, [*steps[1:], (total, "")]):
                spent[kind(step)] += after - at
            count = collections.Counter(step.split()[0] for _, step in steps)
            yield case[1], case[2], total, spent, count["Launch"], count["Pressing"]
        elif step := STEP.match(line):
            steps.append((float(step[1]), step[2].strip()))


def main(arguments: list[str]) -> int:
    only = None
    if arguments[:1] == ["--tests"]:
        only, arguments = arguments[1], arguments[2:]
    rows: dict[str, collections.Counter[str]] = {}
    for log in arguments:
        for group, test, total, spent, launches, presses in read(Path(log).read_text(errors="replace")):
            if only and group != only:
                continue
            row = rows.setdefault(test if only else group, collections.Counter())
            row.update(spent)
            row.update(total=total, tests=1, launches=launches, presses=presses)
    everything: collections.Counter[str] = collections.Counter()
    for row in rows.values():
        everything.update(row)
    rows["all"] = everything
    print(f"{'minutes':<60} {'tests':>5} {'total':>6} " + " ".join(f"{name:>6}" for name in KINDS) + " launches presses")
    for name, row in sorted(rows.items(), key=lambda pair: -pair[1]["total"]):
        minutes = " ".join(f"{row[each] / 60:6.1f}" for each in KINDS)
        print(f"{name:<60} {row['tests']:5} {row['total'] / 60:6.1f} {minutes} {row['launches']:8} {row['presses']:7}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
