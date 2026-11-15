"""Fails on a Form or List row that holds several buttons with the system's style.

tvOS focuses such a row as one cell, and Select on it runs every button in it, in order: the last
one wins, or all of them act. Add Profile's pictures and colours did that (every profile got the
book on grey, docs/bugs/2026-11-15-add-profile-picture-not-taken.md), and so did an extension's
Options and Popup (docs/bugs/2026-11-15-extension-pages-one-row.md).

What it looks for, in every Swift file under Browser/ that has a `Form` or a `List`: a stack or
grid (`HStack`, `VStack`, `ZStack`, `LazyVGrid`, `LazyHGrid`, `Grid`, `ViewThatFits`,
`ScrollView`) whose contents hold two or more controls (Button, Toggle, NavigationLink, a text
field, Menu, Picker, Stepper, Link, ChoiceRow), or a `ForEach` that makes them, with no
`.buttonStyle(...)` other than `.automatic` in it. A style of its own lets each button take focus.
Either fix the row (one control per row, or a style on each button) or, when the stack is not a
row of a Form (a panel or a sheet in the same file), put `// form-rows: <why>` on the line before
it.

What it cannot see: a row built from a view defined in another file, and controls behind a
wrapper of our own (a `FooButton(...)`). So it is a guard for the shape that bit twice, not a
proof. `ExtensionPagesTests` and `ProfileTests.testPictureAndColourAreSaved` check the two rows
on screen.

    python -I scripts/lint/form-rows.py      (mise run lint:form-rows)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
HAS_LIST = re.compile(r"\b(Form|List)\s*[\{\(]")
CONTAINER = re.compile(r"\b(HStack|VStack|ZStack|LazyVGrid|LazyHGrid|Grid|ViewThatFits|ScrollView)\b[^{\n]*\{")
CONTROL = re.compile(
    r"\b(Button|Toggle|NavigationLink|TextField|FormTextField|SecureField|Menu|Picker|Stepper|Link|ChoiceRow)"
    r"\s*[\(\{]"
)
FOR_EACH = re.compile(r"\bForEach\b[^{\n]*\{")
OWN_STYLE = re.compile(r"\.buttonStyle\(\s*(?!\.automatic\b)")
WAIVER = "// form-rows:"


def strip_comments(text: str) -> str:
    """The code with every // comment blanked out (same length, so offsets keep their lines)."""
    return re.sub(r"//[^\n]*", lambda m: " " * len(m.group(0)), text)


def body_end(code: str, start: int) -> int:
    """The index just past the brace that closes the one before `start`."""
    depth = 1
    index = start
    while depth and index < len(code):
        if code[index] == "{":
            depth += 1
        elif code[index] == "}":
            depth -= 1
        index += 1
    return index


def repeats_a_control(body: str) -> bool:
    """A `ForEach` in `body` whose own contents make a control: one control, many times."""
    for match in FOR_EACH.finditer(body):
        if CONTROL.search(body[match.end() : body_end(body, match.end())]):
            return True
    return False


def findings(text: str) -> list[tuple[int, str]]:
    """(line, container) for each row this lint rejects in one file's text."""
    code = strip_comments(text)
    if not HAS_LIST.search(code):
        return []
    lines = text.splitlines()
    found = []
    for match in CONTAINER.finditer(code):
        body = code[match.end() : body_end(code, match.end())]
        if len(CONTROL.findall(body)) < 2 and not repeats_a_control(body):
            continue
        # A stack around a whole Form is the screen's layout, not a row.
        if OWN_STYLE.search(body) or HAS_LIST.search(body):
            continue
        line = code.count("\n", 0, match.start()) + 1
        before = lines[line - 2] if line >= 2 else ""
        if WAIVER in before or WAIVER in lines[line - 1]:
            continue
        found.append((line, match.group(1)))
    return found


def main() -> int:
    total = 0
    for path in sorted((ROOT / "Browser").rglob("*.swift")):
        for line, container in findings(path.read_text(encoding="utf-8")):
            total += 1
            print(
                f"{path.relative_to(ROOT)}:{line}: {container} with several system-style controls: in a Form row "
                "tvOS focuses it as one cell and Select runs them all (scripts/lint/form-rows.py)"
            )
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
