"""Fails on a diagnostics line that can name a site and does not ask whether the tab is private.

A private tab, and every Guest tab is one, leaves no log entry that names its site (AGENTS.md, Privacy
rules). `DiagnosticsLog.page` keeps addresses out, but a line can name a site without an address: only
YouTube has SponsorBlock's segments, so "skipped sponsor from 125 s to 190 s" named the site and, with
the public database, the video; the text of a certificate error holds the host; a userscript made for
one site names it (docs/bugs/2026-12-23-log-names-a-private-tabs-video.md).

The check: in `Browser`, a `Diagnostics.log(` call whose text names SponsorBlock or YouTube, or puts in
a host (`.host()`), an address's scheme, a system error's text (`localizedDescription`) or, in the
files that run add-ons in tabs, an add-on's name (`record.name`), must have `isPrivate` in the call or
in the five lines before it. Any other is listed in private-log.allow with why it is no private tab's.
An entry that matches nothing any more is a finding too.

private-log.allow: `path | the call's text, spaces folded | the reason`.

    python -I scripts/lint/private-log.py      (mise run lint:private-log)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("private-log.allow")
BUG = "docs/bugs/2026-12-23-log-names-a-private-tabs-video.md"

CALL = re.compile(r"\bDiagnostics\.log\(")
NAMES_SITE = re.compile(r"SponsorBlock|YouTube|\.host\(\)|\.scheme\b|\blocalizedDescription\b")
ADD_ON = re.compile(r"\brecord\.name\b")
# The files that run userscripts and extensions in tabs.
IN_TABS = ("UserscriptHost.swift", "ExtensionHost.swift", "ExtensionAPI.swift")
LINES_BEFORE = 5


def calls(text: str) -> list[tuple[int, str, str]]:
    """Each call: its line, its arguments with spaces folded, and those with the lines before it."""
    found = []
    for match in CALL.finditer(text):
        end, depth = match.end(), 1
        while depth and end < len(text):
            depth += {"(": 1, ")": -1}.get(text[end], 0)
            end += 1
        start = text.rfind("\n", 0, match.start()) + 1
        for _ in range(LINES_BEFORE):
            start = text.rfind("\n", 0, max(0, start - 1)) + 1
        found.append(
            (
                text.count("\n", 0, match.start()) + 1,
                " ".join(text[match.end() : end - 1].split()),
                text[start:end],
            )
        )
    return found


def allowed(path: pathlib.Path) -> list[tuple[str, str, str]]:
    entries = []
    for line in path.read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = [part.strip() for part in line.split(" | ")]
        entries.append((parts[0], parts[1], parts[2]) if len(parts) == 3 and all(parts) else ("", line, ""))
    return entries


def findings(root: pathlib.Path, allow: pathlib.Path) -> list[str]:
    found = []
    entries = allowed(allow)
    used = [False] * len(entries)
    for entry in entries:
        if not entry[0]:
            found.append(f"{allow.name}: not `path | the call's text | the reason`: {entry[1]}")
    for path in sorted((root / "Browser").rglob("*.swift")):
        name = path.relative_to(root).as_posix()
        for number, text, context in calls(path.read_text()):
            if not (NAMES_SITE.search(text) or (path.name in IN_TABS and ADD_ON.search(text))):
                continue
            if "isPrivate" in context:
                continue
            match = next((i for i, entry in enumerate(entries) if entry[:2] == (name, text)), None)
            if match is not None:
                used[match] = True
                continue
            found.append(
                f"{name}:{number}: this line can name a site, and nothing near it asks whether the tab is"
                f" private ({BUG}). Use `Diagnostics.log(_:isPrivate:_:)`, or `DiagnosticsLog.addOn` or"
                f" `.failure`; if no private tab gets here, list the call in {allow.name} with why"
            )
    for index, entry in enumerate(entries):
        if entry[0] and not used[index]:
            found.append(f"{allow.name}: matches nothing any more: {entry[0]} | {entry[1]}")
    return found


def main() -> int:
    found = findings(ROOT, ALLOW)
    for finding in found:
        print(finding)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
