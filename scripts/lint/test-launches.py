"""Fails when a test launches the app without the test launch arguments (scripts/test-launch.mts,
BrowserUITests/TestLaunch.swift).

Search suggestions are on by default since 2026-12-05. A test launch that forgets to turn them off
sends what the test types to Google: the run then depends on the network and on Google's rate
limits, and the app's back-off starts partway through it. So every launch carries the arguments:

- UI tests: every `launchArguments =` starts with `TestLaunch.arguments`, and a file that calls
  `.launch()` sets them at least once.
- Scripts (TypeScript, Python, shell under scripts/): every `simctl launch` or `devicectl ...
  process launch` of the app names `testLaunchArgs`, or every flag in it, in the call, or spreads
  a variable whose definition in the same file does. A launch of one of tvOS's own apps
  (`com.apple.…`, the pool's `settingsBundle`) is not the app's. scripts/device/ is left out: it
  installs and opens builds for people, not tests.

Since 2026-12-17 the arguments also keep the first launch's guide to the remote away
(`-WBTestNoRemoteGuide YES`): a fresh install opens on it, and it would take a test's first press.
A script that spelled out only the suggestions flag passed this lint and would meet the guide, so
a launch that spells them out must name every one. The two lists, TestLaunch.swift's and
test-launch.mts's, must hold them all too. The third, since 2027-01-02, keeps the launch out of iCloud
(`-icloud.sync NO`): a test's settings and profiles went to every Apple TV of the account.

    python -I scripts/lint/test-launches.py      (mise run lint:test-launches)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
UI_TESTS = "BrowserUITests"
SCRIPTS = "scripts"
SKIPPED = ("scripts/lint/", "scripts/device/")
SUFFIXES = {".mts", ".ts", ".py", ".sh"}
# A launch carries the arguments when it names the list, or spells out every flag in it.
LIST = "testLaunchArgs"
FLAGS = ("-settings.searchSuggestions", "-WBTestNoRemoteGuide", "-icloud.sync")
LISTS = ("BrowserUITests/TestLaunch.swift", "scripts/test-launch.mts")
SYSTEM_APPS = ("com.apple.", "settingsBundle")

ASSIGN = re.compile(r"launchArguments =\s*")
# `simctl launch`, `'simctl', 'launch'`, `simctl(['launch'`, `process launch`, `'process', 'launch'`.
LAUNCH = re.compile(r"""(simctl|process)\b["']?(\s*,\s*|\s+|\(\[)["']?launch\b(?!ctl)""")
SPREAD = re.compile(r"\.\.\.(\w+)")


def statement(lines: list[str], start: int, limit: int = 8) -> str:
    """The line at `start` and the lines after it until its brackets close."""
    text, depth = "", 0
    for line in lines[start : start + limit]:
        text += line + "\n"
        depth += sum(line.count(c) for c in "([{") - sum(line.count(c) for c in ")]}")
        if depth <= 0:
            break
    return text


def defines_marker(lines: list[str], name: str) -> bool:
    """Whether `const name = …` or `let name = …` in the file names the arguments."""
    pattern = re.compile(rf"\b(const|let|var)\s+{re.escape(name)}\b[^=]*=")
    return any(pattern.search(line) and carries_arguments(statement(lines, i)) for i, line in enumerate(lines))


def carries_arguments(text: str) -> bool:
    """Whether `text` names the arguments' list or every flag in it."""
    return LIST in text or all(flag in text for flag in FLAGS)


def ui_test_findings(root: pathlib.Path) -> list[str]:
    found = []
    for path in sorted((root / UI_TESTS).glob("*.swift")):
        text = path.read_text()
        name = path.relative_to(root)
        for match in ASSIGN.finditer(text):
            line_start = text.rfind("\n", 0, match.start()) + 1
            if text[line_start : match.start()].lstrip().startswith("//"):
                continue
            if not text.startswith("TestLaunch.arguments", match.end()):
                line = text.count("\n", 0, match.start()) + 1
                found.append(f"{name}:{line}: launchArguments must start with TestLaunch.arguments")
        if ".launch()" in text and "TestLaunch.arguments" not in text:
            found.append(f"{name}: launches the app but never sets TestLaunch.arguments")
    return found


def script_findings(root: pathlib.Path) -> list[str]:
    found = []
    for path in sorted((root / SCRIPTS).rglob("*")):
        relative = path.relative_to(root).as_posix()
        if path.suffix not in SUFFIXES or relative.startswith(SKIPPED) or ".test." in path.name:
            continue
        lines = path.read_text().splitlines()
        for index, line in enumerate(lines):
            if line.lstrip().startswith(("//", "#", "*")) or not LAUNCH.search(line):
                continue
            call = statement(lines, index)
            if carries_arguments(call) or any(app in call for app in SYSTEM_APPS):
                continue
            if any(defines_marker(lines, name) for name in SPREAD.findall(call)):
                continue
            found.append(f"{relative}:{index + 1}: launches the app without testLaunchArgs (scripts/test-launch.mts)")
    return found


def list_findings(root: pathlib.Path) -> list[str]:
    """The two lists each hold every flag, so neither side's launches leave one out."""
    found = []
    for relative in LISTS:
        path = root / relative
        if not path.exists():
            continue
        text = path.read_text()
        found += [f"{relative}: the test launch arguments lack {flag}" for flag in FLAGS if flag not in text]
    return found


def findings(root: pathlib.Path) -> list[str]:
    return ui_test_findings(root) + script_findings(root) + list_findings(root)


def main() -> int:
    found = findings(ROOT)
    for line in found:
        print(line)
    if found:
        print(f"{len(found)} test launches without the test launch arguments (scripts/lint/test-launches.py)")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
