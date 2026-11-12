"""Fails on a system alert in the app: a phone lists its buttons, but a press from the phone does nothing.

docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md: the phone remote's screen list presses a
control through `accessibilityActivate`, which never runs a `UIAlertAction`'s handler. SwiftUI's
`.alert` and `.confirmationDialog` present the same `UIAlertController` on tvOS, so they fail the
same way. The app shows `TVDialog` (Browser/UI/TVDialog.swift) instead, whose buttons the phone
presses like any other.

A use that must stay goes into alerts.allow, one line each, `path | the line, trimmed`, with the
reason in a comment above it. An entry that matches nothing any more is a finding too.

    python -I scripts/lint/alerts.py      (mise run lint:alerts)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("alerts.allow")

# Making one: `UIAlertController(`, `UIAlertController.init(`, `UIAlertAction(`.
UIKIT = re.compile(r"\bUIAlert(?:Controller|Action)\s*(?:\(|\.init\b)")
# SwiftUI's modifiers, at the start of a line in a modifier chain or right after a closing
# bracket. `run(.alert(message:))`, a `JavaScriptDialog` case, is neither.
SWIFTUI = re.compile(r"(?:^\s*|[)}\]]\s*)\.(alert|confirmationDialog|actionSheet)\s*\(")


def code(line: str) -> str:
    """The line without a trailing // comment (comments here name the patterns)."""
    return line.split("//", 1)[0]


def findings_in(relative: str, text: str) -> list[tuple[str, int, str, str]]:
    """(path, line number, the line trimmed, why) for each use in one file."""
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        stripped = code(line)
        if UIKIT.search(stripped):
            found.append((relative, number, line.strip(), "a UIKit alert"))
        match = SWIFTUI.search(stripped)
        if match:
            found.append((relative, number, line.strip(), f"SwiftUI's .{match.group(1)}, a UIKit alert on tvOS"))
    return found


def load_allowlist(text: str) -> list[tuple[int, str, str]]:
    """(line number, path, the line) for each entry."""
    entries = []
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        path, _, rest = line.partition("|")
        entries.append((number, path.strip(), rest.strip()))
    return entries


def problems(sources: dict[str, str], allow_text: str) -> list[str]:
    """Each finding no entry covers, and each entry that covers nothing."""
    entries = load_allowlist(allow_text)
    unused = list(entries)
    out = []
    for relative in sorted(sources):
        for path, number, line, why in findings_in(relative, sources[relative]):
            entry = next((e for e in unused if e[1] == path and e[2] == line), None)
            if entry:
                unused.remove(entry)
                continue
            out.append(
                f"{path}:{number}: {why}; a phone cannot press its buttons. Use TVDialog "
                "(docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md), or list it in "
                "scripts/lint/alerts.allow with the reason"
            )
    for number, path, line in unused:
        out.append(f"scripts/lint/alerts.allow:{number}: matches nothing now: {path} | {line}")
    return out


def main() -> int:
    sources = {
        str(path.relative_to(ROOT)): path.read_text(encoding="utf-8")
        for path in sorted((ROOT / "Browser").rglob("*.swift"))
    }
    found = problems(sources, ALLOW.read_text(encoding="utf-8") if ALLOW.exists() else "")
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
