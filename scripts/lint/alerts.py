"""Checks the app's system alerts against what the phone remote's screen list needs from them.

The app asks its questions with tvOS's own alert (`UIAlertController`, and SwiftUI's `.alert` and
`.confirmationDialog`, which present one on tvOS). A phone lists the alert's buttons and a press
chooses the action through UIKit's private path (`SystemAlertPress`, docs/remote.md, The screen
list). The list knows a button only by its title, so two things can go wrong, and both fail here:

- A question only the Siri Remote may answer ("Allow a new phone?") made a system alert. Its
  buttons keep a phone away with identifiers that start with `tvOnly.`, and a system alert's buttons
  never get them, so a phone could press it. A file that sets a `tvOnly.` identifier may not show a
  system alert; those questions are SwiftUI views (Browser/UI/TVQuestionViews.swift).
- An alert whose button titles are the page's words (a `<select>`'s options) not marked with
  `SystemAlertPress.markPageWords`. The list gives each button an identifier made from its title,
  and a control with an identifier is listed while a private tab is on screen, so the page's words
  would reach the phone. A `UIAlertAction` whose title is neither a plain string literal nor
  `String(localized:)` needs the mark in the same function.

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
TV_ONLY = re.compile(r'"tvOnly\.')
# An action's title, up to its style: `UIAlertAction(title: <title>, style:`.
ACTION_TITLE = re.compile(r"\bUIAlertAction\s*\(\s*title:\s*(.+?),\s*style:", re.S)
# The app's own words: a localized string, or a plain literal with nothing interpolated.
APP_WORDS = re.compile(r'^(?:String\(localized:|NSLocalizedString\(|"(?:[^"\\]|\\[^(])*"$)')
FUNC = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*"
    r"(?:(?:private|fileprivate|internal|public|static|override|final|nonisolated)\s+)*func\s")
MARK = "SystemAlertPress.markPageWords("


def code(line: str) -> str:
    """The line without a trailing // comment (comments here name the patterns)."""
    return line.split("//", 1)[0]


def system_alerts(lines: list[str]) -> list[tuple[int, str]]:
    """(line number, what) for each system alert made in these lines."""
    found = []
    for number, line in enumerate(lines, 1):
        stripped = code(line)
        if UIKIT.search(stripped):
            found.append((number, "a UIKit alert"))
        match = SWIFTUI.search(stripped)
        if match:
            found.append((number, f"SwiftUI's .{match.group(1)}, a UIKit alert on tvOS"))
    return found


def function_around(lines: list[str], number: int) -> str:
    """The code of the function that holds line `number`: from its `func` to the next one."""
    start = next((i for i in range(number - 1, -1, -1) if FUNC.match(lines[i])), 0)
    end = next((i for i in range(number, len(lines)) if FUNC.match(lines[i])), len(lines))
    return "\n".join(code(line) for line in lines[start:end])


def findings_in(relative: str, text: str) -> list[tuple[str, int, str, str]]:
    """(path, line number, the line trimmed, why) for each problem in one file."""
    lines = text.splitlines()
    found = []
    if any(TV_ONLY.search(code(line)) for line in lines):
        for number, what in system_alerts(lines):
            found.append((
                relative, number, lines[number - 1].strip(),
                f"{what} in a file with `tvOnly.` identifiers: they never reach a system alert's buttons, "
                "so a phone could answer a question only the Siri Remote may answer. Keep it a SwiftUI "
                "view (Browser/UI/TVQuestionViews.swift)"))
    for number, line in enumerate(lines, 1):
        if not UIKIT.search(code(line)):
            continue
        following = " ".join(code(rest) for rest in lines[number - 1:number + 2])
        match = ACTION_TITLE.search(following)
        if not match or match.start() > len(code(line)):
            continue
        title = match.group(1).strip()
        if APP_WORDS.match(title) or MARK in function_around(lines, number):
            continue
        found.append((
            relative, number, line.strip(),
            f"an alert action titled `{title}`, not the app's own words, in a function without "
            f"{MARK}...): its button would get an identifier made from those words, which a phone "
            "lists while a private tab is on screen"))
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
            out.append(f"{path}:{number}: {why} (or list it in scripts/lint/alerts.allow with the reason)")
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
