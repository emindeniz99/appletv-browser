"""Fails when Browser.xcodeproj/project.pbxproj is not in the order Xcode writes it.

Xcode rewrites the project file on every open: inside each `/* Begin <isa> section */` it sorts
the objects by ID, and it sorts a `membershipExceptions` list case-insensitively. An entry added
by hand (or by an agent) in any other order comes back from Xcode as a diff nobody made, which
dirties the build stamp and blocks fast-forwards (8de3fb3, and the BrowserRemote product
dependency on 2026-11-09). `--fix` writes Xcode's order.

    python -I scripts/lint/pbxproj-order.py [--fix]      (mise run lint:pbxproj)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PROJECT = ROOT / "Browser.xcodeproj" / "project.pbxproj"
BEGIN = re.compile(r"^/\* Begin (\w+) section \*/$")
OBJECT = re.compile(r"^\t\t([0-9A-F]{24}) ")
LIST_START = re.compile(r"^(\t+)membershipExceptions = \($")


def objects(body: list[str]) -> list[list[str]]:
    """Splits a section's lines into objects: one line, or an opening line through `\t\t};`."""
    found, current = [], None
    for line in body:
        if current is None:
            current = [line]
            if not line.rstrip().endswith("{"):
                found.append(current)
                current = None
        else:
            current.append(line)
            if line == "\t\t};":
                found.append(current)
                current = None
    if current is not None:
        raise ValueError(f"unterminated object: {current[0]!r}")
    return found


def object_id(lines: list[str]) -> str:
    match = OBJECT.match(lines[0])
    if not match:
        raise ValueError(f"not an object line: {lines[0]!r}")
    return match.group(1)


def exception_key(line: str) -> str:
    return line.strip().rstrip(",").strip('"').lower()


def ordered(text: str) -> tuple[str, list[str]]:
    """Returns the text in Xcode's order and a finding for each place that was out of order."""
    lines = text.split("\n")
    out, findings, i = [], [], 0
    while i < len(lines):
        line = lines[i]
        begin = BEGIN.match(line)
        start = LIST_START.match(line)
        if begin:
            end = lines.index(f"/* End {begin.group(1)} section */", i)
            body = objects(lines[i + 1 : end])
            fixed = sorted(body, key=object_id)
            if fixed != body:
                findings.append(f"{begin.group(1)} section: objects not sorted by ID")
            out.append(line)
            out.extend(part for obj in fixed for part in obj)
            out.append(lines[end])
            i = end + 1
        elif start:
            end = lines.index(f"{start.group(1)});", i)
            items = lines[i + 1 : end]
            fixed = sorted(items, key=exception_key)
            if fixed != items:
                findings.append(f"line {i + 1}: membershipExceptions not sorted case-insensitively")
            out.append(line)
            out.extend(fixed)
            out.append(lines[end])
            i = end + 1
        else:
            out.append(line)
            i += 1
    return "\n".join(out), findings


def main() -> int:
    text = PROJECT.read_text(encoding="utf-8")
    fixed, findings = ordered(text)
    if not findings:
        return 0
    if "--fix" in sys.argv[1:]:
        PROJECT.write_text(fixed, encoding="utf-8")
        print(f"pbxproj-order: rewrote {PROJECT.relative_to(ROOT)} in Xcode's order")
        return 0
    for finding in findings:
        print(f"{PROJECT.relative_to(ROOT)}: {finding}")
    print("Fix: mise run lint:pbxproj -- --fix (Xcode would rewrite it this way on the next open)")
    return 1


if __name__ == "__main__":
    sys.exit(main())
