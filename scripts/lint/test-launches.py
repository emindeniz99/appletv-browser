"""Fails when a test launches the app without the test launch arguments (scripts/test-launch.mts,
BrowserUITests/TestLaunch.swift).

Search suggestions are on by default since 2026-12-05. A test launch that forgets to turn them off
sends what the test types to Google: the run then depends on the network and on Google's rate
limits, and the app's back-off starts partway through it. So every launch carries the arguments:

- UI tests: every `launchArguments =` starts with `TestLaunch.arguments`, and a file that calls
  `.launch()` sets them at least once.
- Scripts (TypeScript, Python, shell under scripts/): every `simctl launch` or `devicectl ...
  process launch` of the app names `testLaunchArgs` or `-settings.searchSuggestions` in the call,
  or spreads a variable whose definition in the same file does. A launch of one of tvOS's own apps
  (`com.apple.…`, the pool's `settingsBundle`) is not the app's. scripts/device/ is left out: it
  installs and opens builds for people, not tests.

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
MARKERS = ("testLaunchArgs", "-settings.searchSuggestions")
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
    return any(
        pattern.search(line) and any(m in statement(lines, i) for m in MARKERS) for i, line in enumerate(lines)
    )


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
            if any(m in call for m in MARKERS) or any(app in call for app in SYSTEM_APPS):
                continue
            if any(defines_marker(lines, name) for name in SPREAD.findall(call)):
                continue
            found.append(f"{relative}:{index + 1}: launches the app without testLaunchArgs (scripts/test-launch.mts)")
    return found


def findings(root: pathlib.Path) -> list[str]:
    return ui_test_findings(root) + script_findings(root)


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
