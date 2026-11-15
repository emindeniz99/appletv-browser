"""Fails when the app reads a testing flag (`-WB…`) other than from its launch arguments, or reads
one that docs/testing.md's "Launch flags in Release builds" does not list.

The flags are compiled into Release builds (docs/testing.md). Read through `UserDefaults`, whose
search list holds the app's own domain, a value written into the app's container stayed on for
every launch; `LaunchArguments` (BrowserCore) reads the process's arguments only, which end with
the launch. And the table is the one list of what a launch argument can change on the owner's
TV, so a flag missing from it is a switch nobody reviewing the app knows about (the 2026-11-15
publishing checks found six).

The one key still read through `UserDefaults` is `RemotePorts.key` (`WBRemotePortBase`), named
through the constant, not a literal: the simulator pool writes it into each pool simulator's
global defaults, and it only moves the phone remote's ports.

    python -I scripts/lint/launch-flags.py      (mise run lint:launch-flags)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCES = ("Browser", "TopShelf")
DOC = "docs/testing.md"
SECTION = "## Launch flags in Release builds"

# A flag read by key from any defaults object: `UserDefaults.standard.bool(forKey: "WBX")`,
# `device.double(forKey: "WBX")`.
DEFAULTS_READ = re.compile(r'forKey:\s*"(WB[A-Za-z]+)"')
# A flag read from the arguments: `LaunchArguments.current.bool("WBX")`, or by its spelling on
# the command line, `"-WBX"` (`PhoneRemote.argument`, `arguments.firstIndex(of:)`).
ARGUMENT_READS = (
    re.compile(r'LaunchArguments\.current\.(?:bool|string|integer|double|values)\("(WB[A-Za-z]+)"\)'),
    re.compile(r'"-(WB[A-Za-z]+)"'),
)


def swift_files(root: pathlib.Path) -> list[pathlib.Path]:
    return sorted(path for folder in SOURCES for path in (root / folder).rglob("*.swift"))


def documented(root: pathlib.Path) -> set[str]:
    text = (root / DOC).read_text()
    start = text.index(SECTION)
    end = text.find("\n## ", start + len(SECTION))
    return set(re.findall(r"`-(WB[A-Za-z]+)", text[start : end if end != -1 else len(text)]))


def findings(root: pathlib.Path) -> list[str]:
    found = []
    flags: dict[str, str] = {}
    for path in swift_files(root):
        name = path.relative_to(root).as_posix()
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            for match in DEFAULTS_READ.finditer(line):
                found.append(
                    f"{name}:{number}: reads -{match[1]} through UserDefaults; use LaunchArguments.current"
                )
            for pattern in ARGUMENT_READS:
                for match in pattern.finditer(line):
                    flags.setdefault(match[1], f"{name}:{number}")
    listed = documented(root)
    for flag, where in sorted(flags.items()):
        if flag not in listed:
            found.append(f"{where}: -{flag} is not in {DOC}, {SECTION[3:]}")
    return found


def main() -> int:
    found = findings(ROOT)
    for finding in found:
        print(finding)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
