"""Fails on a modifier applied under an `if`, with the bare view in the `else`.

    if isOn { content.accessibilityAction(named: title, action) } else { content }

SwiftUI builds the two branches as two different views, so when the condition changes the view is
removed and inserted again instead of updated: it fades in place where it should slide, and loses
its state and focus. A carried tile's Move Left and Move Right were written so, and swapping places
1 and 2, or the last two, showed no slide on the TV (owner, 2026-11-15). Put the condition inside
the modifier instead (`accessibilityActions { if isOn { … } }`, an optional value, `.disabled`).

    python -I scripts/lint/conditional-modifier.py      (mise run lint:conditional-modifier)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
# `if <condition> { content.<modifiers> } else { content }`, on one line or several. The first
# branch is one expression that starts from `content`; the second is `content` alone.
SHAPE = re.compile(
    r"\bif\b[^{}\n]*\{\s*content\s*\.[^{}]*?(?:\{[^{}]*\}[^{}]*?)*\}\s*else\s*\{\s*content\s*\}",
    re.MULTILINE,
)


def strip_comments(text: str) -> str:
    """The text with each // comment blanked, so a comment that quotes the shape passes."""
    return "\n".join(line.split("//", 1)[0] for line in text.splitlines())


def findings(text: str) -> list[int]:
    """The line numbers where the shape starts."""
    code = strip_comments(text)
    return [code.count("\n", 0, match.start()) + 1 for match in SHAPE.finditer(code)]


def main() -> int:
    found = []
    for path in sorted((ROOT / "Browser").rglob("*.swift")):
        for number in findings(path.read_text(encoding="utf-8")):
            found.append((path, number))
    for path, number in found:
        print(
            f"{path.relative_to(ROOT)}:{number}: a modifier under `if` with the bare view in `else` gives "
            "the view a new identity when the condition changes (no slide, state and focus lost); put "
            "the condition inside the modifier (scripts/lint/conditional-modifier.py)"
        )
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
