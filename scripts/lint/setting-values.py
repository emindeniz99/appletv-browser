"""Fails when a launch argument sets a choice setting to a value the app does not know, such as
`-settings.pointerMode cursor`.

`BrowserSettings` reads each choice setting with `Choice(rawValue: …) ?? .default`, so an unknown
value is not an error: the app quietly uses the default. A test page row in docs/test-pages.md
(13k) asked for `-settings.touchSurface cursor` to test the pointer; the setting's values were
`links`, `movePointer` and `clicksOnly`, so it got Smart Focus and tested something else. (The
setting is `settings.pointerMode` since 2026-11-16, with `PointerMode`'s values.)

This reads the choice settings from Browser/Store/BrowserSettings.swift (the key, and the enum's
cases), then every literal value given to one of them in the docs, the UI tests and the scripts:
`-settings.pointerMode pointer` in prose, `"-settings.pointerMode", "pointer"` or
`'-settings.pointerMode', 'pointer'` in code. A value held in a variable is not checked.

    python -I scripts/lint/setting-values.py      (mise run lint:setting-values)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SETTINGS = "Browser/Store/BrowserSettings.swift"
ENUM_SOURCES = ("Browser", "Packages/BrowserCore/Sources")
SCANNED = ("docs", "BrowserUITests", "scripts", "README.md", "CONTRIBUTING.md", "AGENTS.md")
SUFFIXES = {".md", ".swift", ".mts", ".ts", ".py", ".sh"}
SELF = {"setting-values.py", "test_setting_values.py"}

KEY = re.compile(r'static let (\w+) = "(settings\.\w+)"')
CHOICE = re.compile(r"(\w+)\(rawValue: defaults\.string\(forKey: Keys\.(\w+)\)")
ENUM = re.compile(r"enum (\w+): String\b[^{]*\{")
CASE = re.compile(r"^\s*case ([^/\n]+)")
# `-settings.key value` in prose, or the key and the value as two quoted literals in code.
USE = re.compile(r"""-(settings\.\w+)(?:[ ]+([A-Za-z]\w*)|(["'])\s*,\s*(["'])([^"']*)\4)""")


def choices(root: pathlib.Path) -> dict[str, tuple[str, set[str]]]:
    """Each choice setting's key, with its enum's name and raw values."""
    text = (root / SETTINGS).read_text()
    keys = dict(KEY.findall(text))
    cases: dict[str, set[str]] = {}
    for folder in ENUM_SOURCES:
        for path in sorted((root / folder).rglob("*.swift")):
            source = path.read_text()
            for match in ENUM.finditer(source):
                values = set()
                # The cases up to the enum's closing brace at the start of a line.
                body = source[match.end() : source.find("\n}", match.end())]
                for line in body.splitlines():
                    case = CASE.match(line)
                    # A switch inside the enum (`case .smartFocus: "square.dashed"`) is not a case of it.
                    if not case or any(c in case.group(1) for c in "(:.") or case.group(1).startswith("."):
                        continue
                    for part in case.group(1).split(","):
                        name, _, raw = part.partition("=")
                        raw = raw.strip()
                        values.add(raw.strip('"') if raw else name.strip())
                cases.setdefault(match.group(1), set()).update(values)
    result = {}
    for enum, key in CHOICE.findall(text):
        if key in keys and enum in cases:
            result[keys[key]] = (enum, cases[enum])
    return result


def findings(root: pathlib.Path) -> list[str]:
    known = choices(root)
    found = []
    for entry in SCANNED:
        base = root / entry
        paths = [base] if base.is_file() else sorted(p for p in base.rglob("*") if p.suffix in SUFFIXES)
        for path in paths:
            # This lint and its tests quote wrong values on purpose.
            if not path.is_file() or "node_modules" in path.parts or path.name in SELF:
                continue
            for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
                for use in USE.finditer(line):
                    key, value = use.group(1), use.group(2) or use.group(5)
                    if key not in known:
                        continue
                    enum, values = known[key]
                    if value not in values:
                        found.append(
                            f"{path.relative_to(root)}:{number}: -{key} {value}: {enum} has no such value"
                            f" ({', '.join(sorted(values))}); the app would use its default"
                        )
    return found


def main() -> int:
    if not choices(ROOT):
        print(f"setting-values: no choice settings found in {SETTINGS}; the lint is out of date")
        return 1
    found = findings(ROOT)
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
