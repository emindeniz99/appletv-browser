"""Fails on a colour, font size or corner radius written out in the app instead of read from the tokens.

DESIGN.md's front matter is the one source for every colour, text style and radius
(Packages/BrowserCore/Sources/BrowserCore/DesignTokens.swift transcribes it, and a test holds the two
together). A value typed into a view would drift from it and would not change when Light turns on
(stage 7). Three things fail, in `Browser/` and `TopShelf/`:

- a colour literal: `Color(red:`, `UIColor(white:`, `Color(hue:` and the like, with a number;
- a fixed font size: `.system(size:`, `systemFont(ofSize:` and the other `ofSize:` makers. Use a text
  style (`.font(.body)`, `UIFont.preferredFont(forTextStyle:)`), so tvOS's Larger Text reaches it;
- a corner radius typed as a number: `cornerRadius: 24`, `layer.cornerRadius = 12`,
  `.roundedRectangle(radius: 24)`. Use `RadiusToken` or `PointerToken`;
- a system colour: `.secondary`, `.tertiary`, `.white`, `.black`, `.orange` and the other named hues,
  bare or as `Color.`/`UIColor.`. The system's grey labels measure 3.6:1 and 2.8:1 on the Light
  backdrop and its orange, green and yellow 1.4 to 2.2:1 (design stage 7 audit, L8 and L9); use
  `secondary`, `warning`, `positive` and `destructive`. `.primary` and `.clear` stay: the system's
  primary label is the `primary` token's black and white.

A `Form` section's `header:` or `footer:` must wrap its content in `FormNote`, which draws it in
`secondary`: the system's grey there is 2.6:1 in Dark (design stage 7 review). A section titled by a
string (`Section("Runs On")`) fails too: its title is drawn in the same grey.

The chrome that design stage 7 part B restyles once stage 6 ends is exempt from the system-colour
rule only (`PART_B_FILES`); each file leaves that list as part B reaches it.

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
# Design stage 7 part B: the stage 6 chrome, still being built Dark only, and the old menu that
# stage 6's last branch deletes. A name may not exist yet (ShareMenuView arrives with stage 6b).
PART_B_FILES = {
    "Browser/Browser/CursorView.swift",
    "Browser/Browser/BrowserViewController.swift",
    "Browser/Browser/BrowserViewController+Keyboard.swift",
    "Browser/Browser/BrowserViewController+Sidebar.swift",
    "Browser/Browser/BrowserViewController+SignIn.swift",
    "Browser/UI/ToolbarView.swift",
    "Browser/UI/SidebarView.swift",
    "Browser/UI/SegmentSwitch.swift",
    "Browser/UI/PageMenuView.swift",
    "Browser/UI/ShareMenuView.swift",
    "Browser/UI/BrowserMenuView.swift",
    "Browser/UI/HintToast.swift",
}

COLOR_LITERAL = re.compile(
    r"\b(?:Color|UIColor)\s*\(\s*(?:\.\w+\s*,\s*)?(?:red|white|hue|displayP3Red)\s*:\s*[-+]?[0-9.]")
FONT_SIZE = re.compile(
    r"\.system\(\s*size\s*:|\b(?:systemFont|boldSystemFont|monospacedSystemFont|monospacedDigitSystemFont)"
    r"\(\s*ofSize\s*:|\bUIFont\(name\s*:[^)]*size\s*:|\.custom\([^)]*size\s*:")
RADIUS_LITERAL = re.compile(r"\bcornerRadius\s*[:=]\s*[-+]?[0-9.]|\.roundedRectangle\(\s*radius\s*:\s*[-+]?[0-9.]")
SYSTEM_COLOR_NAMES = "secondary|tertiary|quaternary|white|black|red|orange|yellow|green|mint|teal|cyan|blue|indigo|" \
    "purple|pink|brown|gray|grey"
UIKIT_COLOR_NAMES = "label|secondaryLabel|tertiaryLabel|lightGray|darkGray|system[A-Z]\\w*"
# `Color.white`, `UIColor.systemOrange`, or a bare `.white` that is not a member of something else
# (`components.red`) and not a font weight (`.fontWeight(.black)`, `.weight(.black)`, `weight: .black`).
SYSTEM_COLOR = re.compile(
    r"\b(?:Color|UIColor)\.(?:" + SYSTEM_COLOR_NAMES + "|" + UIKIT_COLOR_NAMES + r")\b"
    r"|(?<![\w)\]])(?<!weight: )(?<![wW]eight\()\.(?:" + SYSTEM_COLOR_NAMES + r")\b(?!:)")
# A token read names tokens that share the system's names (`Theme.color(.secondary)`); it is taken
# out of the line before the system-colour rule looks at it.
# A `header:`/`footer:` closure not wrapped in `FormNote`, or a section titled by a string, which the
# system draws in its grey.
FORM_NOTE = re.compile(r"\b(?:header|footer):\s*\{(?!\s*FormNote\s*\{)|\bSection\(\s*(?:\"|String\()")
FORM_NOTE_WHY = "a Form header or footer in the system's grey: wrap it in `FormNote { … }` (secondary, DESIGN.md, Colors)"
TOKEN_READ = re.compile(r"\bTheme\.(?:color|uiColor|cgColor)\((?:[^()]|\([^()]*\))*\)")

WHY = (
    (COLOR_LITERAL, "a colour literal: read the colour from `Theme.color(_:)` / `Theme.uiColor(_:)` (DesignTokens, DESIGN.md)"),
    (FONT_SIZE, "a fixed font size: use a text style (`.font(.body)`, `UIFont.preferredFont(forTextStyle:)`), "
     "which tvOS's Larger Text follows"),
    (RADIUS_LITERAL, "a corner radius typed as a number: use `RadiusToken` or `PointerToken` (DESIGN.md, Shapes)"),
    (SYSTEM_COLOR, "a system colour: use `Theme.color(.secondary)`, `.warning`, `.positive`, `.destructive` or another "
     "token, which hold their contrast in Light and Dark (DESIGN.md, Colors)"),
)


def code(line: str) -> str:
    """The line without a trailing // comment (comments here name the patterns)."""
    return line.split("//", 1)[0]


def findings_in(relative: str, text: str) -> list[tuple[str, int, str, str]]:
    """(path, line number, the line trimmed, why) for each literal in one file."""
    if relative in EXEMPT_FILES:
        return []
    found = []
    if relative not in PART_B_FILES:
        code_text = "\n".join(code(line) for line in text.splitlines())
        lines = text.splitlines()
        for match in FORM_NOTE.finditer(code_text):
            number = code_text.count("\n", 0, match.start()) + 1
            found.append((relative, number, lines[number - 1].strip(), FORM_NOTE_WHY))
    for number, line in enumerate(text.splitlines(), 1):
        stripped = code(line)
        for pattern, why in WHY:
            if pattern is SYSTEM_COLOR:
                if relative in PART_B_FILES:
                    continue
                checked = TOKEN_READ.sub("", stripped)
            else:
                checked = stripped
            if pattern.search(checked):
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
