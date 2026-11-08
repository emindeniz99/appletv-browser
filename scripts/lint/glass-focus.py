"""Fails on the two glass patterns that made focusable buttons flash white on tvOS.

docs/bugs/2026-11-08-menu-flash.md, "Menu buttons flashed white as focus moved": on a focus
move, a `GlassEffectContainer` around focusable glass buttons, or `.glassProminent` with a
`.clear` tint, lit the row's other buttons white for several frames. `mise run menu-flash` proves it on
video; this catches the code that causes it before anything is built.

    python -I scripts/lint/glass-focus.py      (mise run lint:glass)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTAINER = re.compile(r"\bGlassEffectContainer\b")
PROMINENT = re.compile(r"\.buttonStyle\(\s*\.glassProminent\s*\)")
CLEAR_TINT = re.compile(r"\.tint\([^)]*\.clear")


def code(line: str) -> str:
    """The line without a trailing // comment (the fix's own comments name the patterns)."""
    return line.split("//", 1)[0]


def main() -> int:
    findings = []
    for path in sorted((ROOT / "Browser").rglob("*.swift")):
        lines = path.read_text(encoding="utf-8").splitlines()
        for number, line in enumerate(lines, 1):
            text = code(line)
            if CONTAINER.search(text):
                findings.append((path, number, "GlassEffectContainer around focusable buttons flashes the row white"))
            if PROMINENT.search(text):
                # A clear tint within the same modifier chain (the next few lines).
                window = "\n".join(code(x) for x in lines[number - 1 : number + 4])
                if CLEAR_TINT.search(window):
                    findings.append((path, number, ".glassProminent with a .clear tint flashes white on focus moves"))
    for path, number, why in findings:
        print(f"{path.relative_to(ROOT)}:{number}: {why} (docs/bugs/2026-11-08-menu-flash.md)")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
