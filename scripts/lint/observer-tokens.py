"""Fails on a block observer whose token is dropped, outside the observers made once per launch.

`NotificationCenter.addObserver(forName:object:queue:using:)` keeps its block until
`removeObserver` is called with the token it returns. A token dropped on the floor keeps the block
for the life of the app. Each profile switch makes a new browser and a new media center, so their
observers piled up: one audio interruption wrote a log line for every switch since the launch, and
an old browser kept listening for the app going to the background
(docs/bugs/2026-12-01-profile-switch-old-audio.md). Hold a `NotificationObservation` (BrowserCore)
instead, which removes its observer when it is released, or keep the token and remove it.

The check: in the app, Top Shelf and the packages' sources, an `addObserver(` call with `forName:`
(the block form; Foundation removes a selector observer by itself when the observer goes) that
starts a statement: its result is not assigned, returned, passed or put in a list. Each one made
once per launch is listed in observer-tokens.allow with why; an entry that matches nothing any more
is a finding too.

observer-tokens.allow: `path | the notification's name as written | why it is made once per launch`.

    python -I scripts/lint/observer-tokens.py      (mise run lint:observer-tokens)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("observer-tokens.allow")
BUG = "docs/bugs/2026-12-01-profile-switch-old-audio.md"

CALL = re.compile(r"\baddObserver\(")
# What may stand before the call when its result is dropped: nothing, or the receiver.
RECEIVER_ONLY = re.compile(r"^\s*(?:[\w.]+\.)?$")
# A line that hands the next one's value on: an argument, an element, an assignment, a return.
HANDS_ON = re.compile(r"(?:[(\[,=]|\breturn|\+=)\s*$")
NAME = re.compile(r"forName:\s*([^,]+?)\s*,")


def code(line: str) -> str:
    return line.split("//", 1)[0]


def statement(lines: list[str], start: int, column: int) -> str:
    """The call starting at `lines[start][column:]`, through the line where its parentheses close."""
    text, depth = "", 0
    for offset, line in enumerate(lines[start : start + 12]):
        part = code(line)[column:] if offset == 0 else code(line)
        text += part + "\n"
        depth += part.count("(") - part.count(")")
        if depth <= 0:
            break
    return text


def previous_code(lines: list[str], index: int) -> str:
    for line in reversed(lines[:index]):
        text = code(line).strip()
        if text:
            return text
    return ""


def findings(text: str) -> list[tuple[int, str]]:
    """The line and the notification's name of each block observer whose token is dropped."""
    lines = text.splitlines()
    found = []
    for index, line in enumerate(lines):
        body = code(line)
        match = CALL.search(body)
        if not match:
            continue
        call = statement(lines, index, match.start())
        if "forName:" not in call:
            continue
        if not RECEIVER_ONLY.match(body[: match.start()]) or HANDS_ON.search(previous_code(lines, index)):
            continue
        name = NAME.search(call)
        found.append((index + 1, name.group(1) if name else "?"))
    return found


def swift_files(root: pathlib.Path) -> list[pathlib.Path]:
    folders = [root / "Browser", root / "TopShelf", *sorted((root / "Packages").glob("*/Sources"))]
    return sorted(path for folder in folders if folder.exists() for path in folder.rglob("*.swift"))


def allowed(path: pathlib.Path) -> list[tuple[str, str, str]]:
    entries = []
    for line in path.read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = [part.strip() for part in line.split(" | ")]
        entries.append((parts[0], parts[1], parts[2]) if len(parts) == 3 and all(parts) else ("", line, ""))
    return entries


def check(root: pathlib.Path, allow: pathlib.Path) -> list[str]:
    problems = []
    entries = allowed(allow)
    used = [False] * len(entries)
    for entry in entries:
        if not entry[0]:
            problems.append(f"{allow.name}: not `path | name | the reason`: {entry[1]}")
    for path in swift_files(root):
        name = path.relative_to(root).as_posix()
        for number, notification in findings(path.read_text(encoding="utf-8")):
            match = next(
                (i for i, entry in enumerate(entries) if not used[i] and entry[:2] == (name, notification)), None
            )
            if match is not None:
                used[match] = True
                continue
            problems.append(
                f"{name}:{number}: the token of this observer of {notification} is dropped, so the notification"
                f" center keeps its block for the life of the app ({BUG}). Hold a NotificationObservation"
                f" (BrowserCore), or list it in {allow.name} if it is made once per launch"
            )
    for index, entry in enumerate(entries):
        if entry[0] and not used[index]:
            problems.append(f"{allow.name}: matches nothing any more: {entry[0]} | {entry[1]}")
    return problems


def main() -> int:
    problems = check(ROOT, ALLOW)
    for problem in problems:
        print(problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
