"""Checks every script the app puts into a page's own world, and what such a script may carry.

A script in the page's world shares the page's JavaScript, so a page can take what it holds. It
can prepare a frame's window before the frame's first document comes: WebKit gives that first
empty document no user scripts and keeps its window for the document that comes, so the
browser's script finds the page's built-ins there
(docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). And it can walk `caller` up from any
built-in a sloppy-mode script calls, to that script's source
(docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md). Two checks:

- Every place that puts a script into the page's world is listed in page-world.allow with the
  test that tries it in a frame the page prepared (`test: <Class>/<test>`, which must exist), or
  why no such frame can hold it. A new one fails until it is listed.
- No name or token made at random and kept beyond one page load (a stored property or a
  `static`, set from `UUID()` or a random number): a page that reads it in one load could compare
  it with another load's, in another tab, a private tab or another profile. Page-world scripts
  take their names from the navigation's `PageWorldNames`. One that never reaches a page's world
  is listed with the reason.

page-world.allow: `path | the line, trimmed | test: <Class>/<test>[, …]` or `path | the line,
trimmed | <why none is needed>`. An entry that matches nothing any more is a finding too.

    python -I scripts/lint/page-world.py      (mise run lint:page-world)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("page-world.allow")
SOURCES = ("Browser", "Packages/BrowserCore/Sources", "TopShelf")
TESTS = ("BrowserUITests", "Packages/BrowserCore/Tests")

# Where a script reaches the page's world: a `PageScript` or `UserscriptInjection` in `.page`, the
# ternaries that choose it, the base page script (the video shim), and WebKit's page world for an
# evaluation.
MARKERS = [
    (re.compile(r"\bworld:\s*\.page\b"), "a script in the page's world"),
    (re.compile(r"\?\s*\.page\s*:\s*(?:\.isolated\b|world\b)"), "a script that may go into the page's world"),
    (re.compile(r"\bPageScripts\.videoShim\("), "the video shim, in the page's world of every frame"),
    (re.compile(r"\bcontentWorld\?\.pageWorld\b"), "an evaluation in the page's world"),
    (re.compile(r"\bengine\.evaluateJavaScript\(\s*script\s*\)"), "an evaluation in the page's world"),
]
# A stored value made at random: a property of a type (four spaces in) or a `static` one.
STORED_RANDOM = re.compile(
    r"^(?:    |.*\bstatic\s)(?:@\w+(?:\([^)]*\))?\s+)*"
    r"(?:(?:private|fileprivate|public|internal|static|lazy|nonisolated|final)\s+)*"
    r"(?:let|var)\s+\w+[^=]*=.*(?:UUID\(\)|\.random\(|\brandom\(\)|SecRandomCopyBytes|arc4random)")
STATE = re.compile(r"@State\b")
TEST_NAME = re.compile(r"^(\w+)/(\w+)$")


def code(line: str) -> str:
    """The line without a trailing // comment."""
    return line.split("//", 1)[0]


def findings_in(relative: str, text: str) -> list[tuple[str, int, str, str]]:
    """(path, line number, the line trimmed, what) for each place this check looks at."""
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        stripped = code(line)
        if stripped.lstrip().startswith("///"):
            continue
        for pattern, what in MARKERS:
            if pattern.search(stripped):
                found.append((relative, number, line.strip(), what))
                break
        else:
            if STORED_RANDOM.search(stripped) and not STATE.search(stripped):
                found.append((relative, number, line.strip(), "a random value kept beyond one page load"))
    return found


def load_allowlist(text: str) -> list[tuple[int, str, str, str]]:
    """(line number, path, the line, why) for each entry."""
    entries = []
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = [part.strip() for part in line.split(" | ")]
        if len(parts) != 3:
            entries.append((number, "", line.strip(), ""))
            continue
        entries.append((number, parts[0], parts[1], parts[2]))
    return entries


def named_tests(why: str) -> list[str]:
    """The `<Class>/<test>` names an entry gives after `test:`."""
    if not why.startswith("test:"):
        return []
    return [name.strip() for name in why[len("test:"):].split(",") if name.strip()]


def test_exists(name: str, tests: dict[str, str]) -> bool:
    """Whether a test file declares the class (or suite) and the test function `name` names."""
    match = TEST_NAME.match(name)
    if not match:
        return False
    owner, function = match.groups()
    declares = re.compile(rf"\b(?:class|struct)\s+{owner}\b")
    defines = re.compile(rf"\bfunc\s+{function}\s*\(")
    return any(declares.search(text) and defines.search(text) for text in tests.values())


def problems(sources: dict[str, str], tests: dict[str, str], allow_text: str) -> list[str]:
    """Each finding no entry covers, each entry whose test is missing, each entry that covers nothing."""
    entries = load_allowlist(allow_text)
    unused = list(entries)
    out = []
    for number, path, line, why in entries:
        if not path or not why:
            out.append(f"scripts/lint/page-world.allow:{number}: not `path | line | why`: {line}")
            continue
        for name in named_tests(why):
            if not test_exists(name, tests):
                out.append(f"scripts/lint/page-world.allow:{number}: no test {name} (as <Class>/<test>)")
    for relative in sorted(sources):
        for path, number, line, what in findings_in(relative, sources[relative]):
            entry = next((e for e in unused if e[1] == path and e[2] == line), None)
            if entry:
                unused.remove(entry)
                continue
            out.append(
                f"{path}:{number}: {what}, not in scripts/lint/page-world.allow: list it with the test that "
                "tries it in a frame the page prepared before its first document, or why none can hold it; "
                "a name made at random for a page-world script comes from the navigation's PageWorldNames")
    for number, path, line, _ in unused:
        if path:
            out.append(f"scripts/lint/page-world.allow:{number}: matches nothing now: {path} | {line}")
    return out


def read(folders: tuple[str, ...]) -> dict[str, str]:
    return {
        str(path.relative_to(ROOT)): path.read_text(encoding="utf-8")
        for folder in folders
        for path in sorted((ROOT / folder).rglob("*.swift"))
        if "/Tests/" not in str(path.relative_to(ROOT)) or folder in TESTS
    }


def main() -> int:
    sources = {path: text for path, text in read(SOURCES).items() if "/Tests/" not in path}
    found = problems(sources, read(TESTS), ALLOW.read_text(encoding="utf-8") if ALLOW.exists() else "")
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
