"""Fails on a package test that asserts how much wall time passed.

The package tests run in parallel, and a CI runner can be starved for longer than any such bound:
on 2026-12-17 a task that does nothing took 33.8 s to be waited for, and `#expect(... < .seconds(30))`
failed although Deadline was right. Judge a test by what happened instead: a signal the code gives,
the CPU time the work took (`threadCPUTime`), or a wait for something that should happen with a
budget only a hang reaches (docs/testing.md, Timing in tests).

It looks at each `#expect(` and `#require(` in Packages/*/Tests that compares a wall-clock reading
(`ContinuousClock.now - start`, `Date().timeIntervalSince(...)`, ...) or a value measured from one
(`let waited = .now - start`, `clock.measure { }`) against a bound. A deliberate case carries
`// wall-time-ok: <why>` on its line or the line above.

    python -I scripts/lint/wall-time.py      (mise run lint:wall-time)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
# A wall-clock reading that is an amount of time, not a moment.
ELAPSED = re.compile(
    r"\b(?:ContinuousClock|SuspendingClock)\.now\s*-"
    r"|\.now\s*-\s*\w"
    r"|\bDate\(\)\.timeIntervalSince\("
    r"|\bDate\(\)\.timeIntervalSince1970\s*-"
    r"|\btimeIntervalSinceNow\b"
    r"|\bCFAbsoluteTimeGetCurrent\(\)\s*-"
    r"|\bsystemUptime\s*-"
    r"|-\s*(?:ProcessInfo\.processInfo\.)?systemUptime\b"
    r"|-\s*(?:ContinuousClock|SuspendingClock)\.now\b"
)
# `let waited = <elapsed>` or `let took = clock.measure {`: the name holds an amount of wall time.
MEASURED = re.compile(r"\b(?:let|var)\s+(\w+)\s*(?::[^=]+)?=\s*(.*)$")
CLOCK_MEASURE = re.compile(r"\b\w*[Cc]lock(?:\(\))?\.measure\s*\{")
LOOP = re.compile(r"\bfor\s+(\w+)\s+in\s+\[([^\]]*)\]")
ASSERTION = re.compile(r"#(?:expect|require)\(")
COMPARISON = re.compile(r"(?<![-=<>!])(?:<=?|>=?)(?![=>])")
OPT_OUT = re.compile(r"//\s*wall-time-ok:\s*\S")


def code(line: str) -> str:
    return line.split("//", 1)[0]


def statement(lines: list[str], start: int) -> str:
    """The assertion starting on `lines[start]`, through the line where its parentheses close."""
    text, depth = "", 0
    for line in lines[start : start + 12]:
        part = code(line)
        text += part + "\n"
        depth += part.count("(") - part.count(")")
        if depth <= 0:
            break
    return text


def findings(text: str) -> list[int]:
    """The line numbers of assertions that bound elapsed wall time, opted-out ones left out."""
    lines = text.splitlines()
    measured: set[str] = set()
    found = []
    for index, line in enumerate(lines):
        body = code(line)
        assigned = MEASURED.search(body)
        if assigned and (ELAPSED.search(assigned.group(2)) or CLOCK_MEASURE.search(assigned.group(2))):
            measured.add(assigned.group(1))
        loop = LOOP.search(body)
        if loop and any(re.search(rf"\b{name}\b", loop.group(2)) for name in measured):
            measured.add(loop.group(1))
        if not ASSERTION.search(body):
            continue
        assertion = statement(lines, index)
        if not COMPARISON.search(assertion):
            continue
        if not (ELAPSED.search(assertion) or CLOCK_MEASURE.search(assertion) or any(re.search(rf"\b{name}\b", assertion) for name in measured)):
            continue
        if OPT_OUT.search(line) or (index > 0 and OPT_OUT.search(lines[index - 1])):
            continue
        found.append(index + 1)
    return found


def main() -> int:
    found = []
    for path in sorted(ROOT.glob("Packages/*/Tests/**/*.swift")):
        for number in findings(path.read_text(encoding="utf-8")):
            found.append((path, number))
    for path, number in found:
        print(
            f"{path.relative_to(ROOT)}:{number}: asserts elapsed wall time, which a starved parallel run "
            "stretches past any bound; judge by a signal, threadCPUTime or a budget only a hang reaches, "
            "or mark it `// wall-time-ok: <why>` (scripts/lint/wall-time.py)"
        )
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
