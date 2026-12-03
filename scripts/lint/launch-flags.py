"""Fails when the app reads a testing flag (`-WB…`) other than from its launch arguments, reads one
that docs/testing.md's "Launch flags in Release builds" does not list, reads one in a file the
distribution build compiles, or gives TestMode a member its distribution stand-in lacks.

The flags are compiled into Release builds (docs/testing.md). Read through `UserDefaults`, whose
search list holds the app's own domain, a value written into the app's container stayed on for
every launch; `LaunchArguments` (BrowserCore) reads the process's arguments only, which end with
the launch. And the table is the one list of what a launch argument can change on the owner's
TV, so a flag missing from it is a switch nobody reviewing the app knows about (the 2026-11-15
publishing checks found six).

The one key still read through `UserDefaults` is `RemotePorts.key` (`WBRemotePortBase`), named
through the constant, not a literal: the simulator pool writes it into each pool simulator's
global defaults, and it only moves the phone remote's ports.

The distribution build (docs/testing.md, The distribution build) has no testing flags: it leaves
out the files Config/Distribution.xcconfig names in EXCLUDED_SOURCE_FILE_NAMES (TestMode.swift and
the storage probes) and compiles TestModeDistribution.swift, with each flag's normal value, in their
place. A flag read anywhere else (a `LaunchArguments` call, a `"-WB…"` literal, the process's
arguments or environment) would be in that build too, or stop it, so it is a finding here, before
any build.

The packages are compiled into every build and have no EXCLUDED_SOURCE_FILE_NAMES. Their one way at
the launch's input is `LaunchArguments.swift`, inside `#if !DISTRIBUTION`; any other read there is
a finding. The lint walked only Browser and TopShelf until the 2026-12-03 audit (L5).

    python -I scripts/lint/launch-flags.py      (mise run lint:launch-flags)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCES = ("Browser", "TopShelf")
# Every package's sources, which the app and the distribution build compile whole.
PACKAGES = "Packages/*/Sources"
# The one package file that may read the launch's input, and only inside `#if !DISTRIBUTION`.
PACKAGE_READER = "LaunchArguments.swift"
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
    # TestMode's own helper for the phone remote's flags.
    re.compile(r'\bfirst\("(WB[A-Za-z]+)"\)'),
)
# A flag named inside a string, such as a log line: its name would be in the distribution build.
STRING_MENTION = re.compile(r'"[^"]*-(WB[A-Za-z]+)')
# Any other way at the launch's input (its arguments or its environment), which only the files the
# distribution build leaves out may use.
ARGUMENT_ACCESS = re.compile(
    r"\bLaunchArguments\b|ProcessInfo\.processInfo\.(?:arguments|environment)|CommandLine\.|\bgetenv\("
)
DISTRIBUTION = "Config/Distribution.xcconfig"
STAND_IN = "TestModeDistribution.swift"
# A top-level declaration, which names the type the members under it belong to.
TOP_LEVEL = re.compile(r"^(?:[a-z]+ )*(?:enum|struct|class|actor|extension) (\w+)")
# A member of that type another file can use: `static let x`, `static func x(`, not `private`.
MEMBER = re.compile(r"^    (?:@\w+(?:\([^)]*\))? )*(?:nonisolated )?static (?:let|var|func) (\w+)")


def swift_files(root: pathlib.Path) -> list[pathlib.Path]:
    folders = [root / folder for folder in SOURCES] + sorted(root.glob(PACKAGES))
    return sorted(path for folder in folders for path in folder.rglob("*.swift"))


def in_package(root: pathlib.Path, path: pathlib.Path) -> bool:
    return path.relative_to(root).parts[0] == "Packages"


def kept_out(lines: list[str]) -> list[bool]:
    """For each line, whether it sits in a branch the distribution build does not compile: under
    `#if !DISTRIBUTION`, or the `#else` of `#if DISTRIBUTION`."""
    branches: list[str] = []
    out = []
    for line in lines:
        directive = line.strip()
        if directive.startswith("#if "):
            branches.append(directive[4:].strip())
        elif directive.startswith("#elseif ") and branches:
            branches[-1] = directive[8:].strip()
        elif directive == "#else" and branches:
            branches[-1] = "else " + branches[-1]
        elif directive == "#endif" and branches:
            branches.pop()
        out.append(any(branch in ("!DISTRIBUTION", "else DISTRIBUTION") for branch in branches))
    return out


def documented(root: pathlib.Path) -> set[str]:
    text = (root / DOC).read_text()
    start = text.index(SECTION)
    end = text.find("\n## ", start + len(SECTION))
    return set(re.findall(r"`-(WB[A-Za-z]+)", text[start : end if end != -1 else len(text)]))


def left_out_of_distribution(root: pathlib.Path) -> set[str]:
    """The file names the distribution build does not compile."""
    match = re.search(r"^EXCLUDED_SOURCE_FILE_NAMES\s*=(.*)$", (root / DISTRIBUTION).read_text(), re.MULTILINE)
    return set(match[1].split()) if match else set()


def stand_in_findings(root: pathlib.Path, left_out: set[str]) -> list[str]:
    """TestMode members the distribution build's stand-in does not declare.

    The stand-in replaces the left-out files, so a member they give TestMode and it lacks stops
    the distribution build, which only the milestone check compiles (`lint:distribution`).
    """
    wanted: dict[str, str] = {}
    declared: set[str] = set()
    for path in swift_files(root):
        if in_package(root, path) or (path.name not in left_out and path.name != STAND_IN):
            continue
        owner = None
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if top := TOP_LEVEL.match(line):
                owner = top[1]
            elif owner == "TestMode" and (member := MEMBER.match(line)):
                if path.name == STAND_IN:
                    declared.add(member[1])
                else:
                    wanted.setdefault(member[1], f"{path.relative_to(root).as_posix()}:{number}")
    return [
        f"{where}: TestMode.{name} has no normal value in {STAND_IN}, so the distribution build stops"
        for name, where in sorted(wanted.items())
        if name not in declared
    ]


def findings(root: pathlib.Path) -> list[str]:
    found = []
    flags: dict[str, str] = {}
    left_out = left_out_of_distribution(root)
    for path in swift_files(root):
        name = path.relative_to(root).as_posix()
        lines = path.read_text().splitlines()
        package = in_package(root, path)
        guarded = kept_out(lines)
        for number, line in enumerate(lines, 1):
            if line.lstrip().startswith("//"):
                continue
            for match in DEFAULTS_READ.finditer(line):
                found.append(
                    f"{name}:{number}: reads -{match[1]} through UserDefaults; use LaunchArguments.current"
                )
            reads = [match[1] for pattern in ARGUMENT_READS for match in pattern.finditer(line)]
            for flag in reads:
                flags.setdefault(flag, f"{name}:{number}")
            if package:
                compiled = not guarded[number - 1]
                if (reads or ARGUMENT_ACCESS.search(line)) and (path.name != PACKAGE_READER or compiled):
                    found.append(
                        f"{name}:{number}: reads the launch's input in a package; only {PACKAGE_READER} may,"
                        " inside `#if !DISTRIBUTION`, and the flag is read in TestMode.swift"
                    )
                elif compiled and (mention := STRING_MENTION.search(line)):
                    found.append(
                        f"{name}:{number}: names -{mention[1]} in a string the distribution build compiles;"
                        " leave the flag's name out of it"
                    )
            elif path.name not in left_out and (reads or ARGUMENT_ACCESS.search(line)):
                found.append(
                    f"{name}:{number}: reads the launch arguments in a file the distribution build compiles;"
                    f" read the flag in TestMode.swift and give it its normal value in TestModeDistribution.swift"
                )
            elif path.name not in left_out and (mention := STRING_MENTION.search(line)):
                found.append(
                    f"{name}:{number}: names -{mention[1]} in a string the distribution build compiles;"
                    " leave the flag's name out of it"
                )
    found += stand_in_findings(root, left_out)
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
