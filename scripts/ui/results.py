#!/usr/bin/env python3
"""What a test run left out, read from its log. xcodebuild ends with 0 when tests skipped themselves,
and when it ran none at all, so its status alone let the full check record a pass for tests nobody
ran (docs/bugs/2026-12-23-full-check-passes-with-skipped-tests.md).

  results.py ui <log> <Class>[/<test>] ...    the UI tests asked for: each one declared must have
                                              run (scripts/ui/classes.py reads them), none beside
                                              them, and a skipped one must be in known-skips.txt
  results.py package <log>                    the package tests' skips, by the same list

Prints a line for each test left out, for the summaries of ui:only and the full check; exit status 1
when one of them is not allowed. The scripts run it with the system's Python (3.9).
"""

import re
import sys
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

here = Path(__file__).resolve().parent
spec = spec_from_file_location("classes", here / "classes.py")
classes = module_from_spec(spec)
spec.loader.exec_module(classes)

KNOWN = here / "known-skips.txt"

CASE = re.compile(r"^Test Case '-\[BrowserUITests\.(\w+) (\w+)\]' (passed|failed|skipped)", re.MULTILINE)
REASON = re.compile(r"-\[BrowserUITests\.(\w+) (\w+)\] : Test skipped(?: - (.*))?$", re.MULTILINE)
# Swift Testing: `➜ Test benchmark() skipped.`, or `… skipped: "<reason>"`; a skipped suite the same. The
# name is a function's or a quoted title, which may hold the word itself.
PACKAGE = re.compile(
    r"""^\S+ (?:Test|Suite) ("(?:[^"\\]|\\.)*"|[^"\s]\S*) skipped(?:\.|: "?(.*?)"?\.?)?$""", re.MULTILINE
)


def known(text: str) -> dict[str, str]:
    """The allowed skips: the name, and what the reason must hold."""
    lines = [line.strip() for line in text.splitlines()]
    pairs = [line.split(" | ", 1) for line in lines if line and not line.startswith("#")]
    return {name.strip(): "" if reason.strip() == "-" else reason.strip() for name, reason in pairs}


def skip_line(name: str, reason: str, allowed: dict[str, str]) -> tuple[str, bool]:
    why = reason or "no reason given"
    if name in allowed and allowed[name] in reason:
        return f"skipped  {name}: {why} (known)", True
    return f"SKIPPED  {name}: {why} (not allowed by scripts/ui/{KNOWN.name})", False


def ui(log: str, asked: list[str], tests: dict[str, list[str]], allowed: dict[str, str]) -> tuple[list[str], bool]:
    """The lines to print, and whether everything asked for ran or may be skipped."""
    wanted: list[str] = []
    for name in asked:
        wanted += [name] if "/" in name else [f"{name}/{test}" for test in tests.get(name, [])]
        if "/" not in name and not tests.get(name):
            wanted.append(name)
    ran = {f"{found[0]}/{found[1]}": found[2] for found in CASE.findall(log)}
    reasons = {f"{found[0]}/{found[1]}": found[2] for found in REASON.findall(log)}
    lines = []
    passes = True
    for name in dict.fromkeys(wanted):
        if name not in ran:
            lines.append(f"NOT RUN  {name}")
            passes = False
        elif ran[name] == "skipped":
            line, fine = skip_line(name, reasons.get(name, ""), allowed)
            lines.append(line)
            passes = passes and fine
    for name in ran:
        if name not in wanted:
            lines.append(f"UNKNOWN  {name} ran, and scripts/ui/classes.py does not count it")
            passes = False
    return lines, passes


def package(log: str, allowed: dict[str, str]) -> tuple[list[str], bool]:
    skips = [skip_line(f"package/{name}", reason, allowed) for name, reason in PACKAGE.findall(log)]
    return [line for line, _ in skips], all(fine for _, fine in skips)


def main(arguments: list[str]) -> int:
    allowed = known(KNOWN.read_text())
    if len(arguments) >= 3 and arguments[0] == "ui":
        log = Path(arguments[1]).read_text(errors="replace")
        lines, passes = ui(log, arguments[2:], classes.declared(classes.repository()), allowed)
    elif len(arguments) == 2 and arguments[0] == "package":
        lines, passes = package(Path(arguments[1]).read_text(errors="replace"), allowed)
    else:
        print(__doc__, file=sys.stderr)
        return 2
    for line in lines:
        print(line)
    return 0 if passes else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
