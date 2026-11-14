"""Fails on a colour, font size or corner radius written out in the app instead of read from the tokens.

DESIGN.md's front matter is the one source for every colour, text style and radius
(Packages/BrowserCore/Sources/BrowserCore/DesignTokens.swift transcribes it, and a test holds the two
together). A value typed into a view would drift from it and would not change when Light turns on
(stage 7). Three things fail, in `Browser/` and `TopShelf/`:

- a colour literal: `Color(red:`, `UIColor(white:`, `Color(hue:` and the like, with a number;
- a fixed font size: `.system(size:`, `systemFont(ofSize:` and the other `ofSize:` makers. Use a text
  style (`.font(.body)`, `UIFont.preferredFont(forTextStyle:)`), so tvOS's Larger Text reaches it;
- a corner radius typed as a number: `cornerRadius: 24`, `layer.cornerRadius = 12`,
  `.roundedRectangle(radius: 24)`. Use `RadiusToken` or `PointerToken`.

Not covered: named system colours (`.white`, `.purple`) and `.secondary`; the screens that still use
them are restyled in the stages that rebuild them (docs/design/2026-11-12-safari-for-tvos.md).

`Browser/UI/TVDialog.swift` is exempt as a whole: it imitates the system alert's own sizes and is
shown only when the real alert cannot be used (DESIGN.md, Tokens in code). A use that must stay
elsewhere goes into design-tokens.allow, one line each, `path | the line, trimmed`, with the reason
in a comment above it. An entry that matches nothing any more is a finding too.

    python -I scripts/lint/design-tokens.py      (mise run lint:tokens)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("design-tokens.allow")
SCANNED = ("Browser", "TopShelf")
EXEMPT_FILES = {"Browser/UI/TVDialog.swift"}

COLOR_LITERAL = re.compile(
    r"\b(?:Color|UIColor)\s*\(\s*(?:\.\w+\s*,\s*)?(?:red|white|hue|displayP3Red)\s*:\s*[-+]?[0-9.]")
FONT_SIZE = re.compile(
    r"\.system\(\s*size\s*:|\b(?:systemFont|boldSystemFont|monospacedSystemFont|monospacedDigitSystemFont)"
    r"\(\s*ofSize\s*:|\bUIFont\(name\s*:[^)]*size\s*:|\.custom\([^)]*size\s*:")
RADIUS_LITERAL = re.compile(r"\bcornerRadius\s*[:=]\s*[-+]?[0-9.]|\.roundedRectangle\(\s*radius\s*:\s*[-+]?[0-9.]")

WHY = (
    (COLOR_LITERAL, "a colour literal: read the colour from `Theme.color(_:)` / `Theme.uiColor(_:)` (DesignTokens, DESIGN.md)"),
    (FONT_SIZE, "a fixed font size: use a text style (`.font(.body)`, `UIFont.preferredFont(forTextStyle:)`), "
     "which tvOS's Larger Text follows"),
    (RADIUS_LITERAL, "a corner radius typed as a number: use `RadiusToken` or `PointerToken` (DESIGN.md, Shapes)"),
)


def code(line: str) -> str:
    """The line without a trailing // comment (comments here name the patterns)."""
    return line.split("//", 1)[0]


def findings_in(relative: str, text: str) -> list[tuple[str, int, str, str]]:
    """(path, line number, the line trimmed, why) for each literal in one file."""
    if relative in EXEMPT_FILES:
        return []
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        stripped = code(line)
        for pattern, why in WHY:
            if pattern.search(stripped):
                found.append((relative, number, line.strip(), why))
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
            out.append(f"{path}:{number}: {why} (or list it in scripts/lint/design-tokens.allow with the reason)")
    for number, path, line in unused:
        out.append(f"scripts/lint/design-tokens.allow:{number}: matches nothing now: {path} | {line}")
    return out


def main() -> int:
    sources = {
        str(path.relative_to(ROOT)): path.read_text(encoding="utf-8")
        for folder in SCANNED
        for path in sorted((ROOT / folder).rglob("*.swift"))
    }
    found = problems(sources, ALLOW.read_text(encoding="utf-8") if ALLOW.exists() else "")
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
