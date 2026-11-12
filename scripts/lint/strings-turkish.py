"""Fails when a string in a String Catalog has no Turkish.

The app ships in English and Turkish (README.md, Strings). `bash scripts/strings-sync.sh` pulls new
strings from the code into Localizable.xcstrings with English only, and nothing failed when the
Turkish was not added afterwards: by 2026-11-12 five strings shown on screen (two save errors, two
add-on storage messages and an extension's rule count) had none, so a Turkish TV showed them in
English. Every string of every committed catalog needs a translated Turkish value, each plural or
device variation included. A string Xcode marked stale (gone from the code) or one marked
"Don't translate" is skipped.

    python -I scripts/lint/strings-turkish.py      (mise run lint:strings)
"""

import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
LANGUAGE = "tr"


def catalogs(root: pathlib.Path) -> list[str]:
    listed = subprocess.run(
        ["git", "-C", str(root), "ls-files", "*.xcstrings"], capture_output=True, text=True, check=True
    )
    return [name for name in listed.stdout.splitlines() if name]


def units(node) -> list[dict]:
    """Every `stringUnit` under a localization: one, or one per plural, device or substitution case."""
    if not isinstance(node, dict):
        return []
    found = [node["stringUnit"]] if isinstance(node.get("stringUnit"), dict) else []
    for key, value in node.items():
        if key != "stringUnit":
            found += units(value)
    return found


def findings(name: str, catalog: dict) -> list[str]:
    found = []
    for key, entry in catalog.get("strings", {}).items():
        if entry.get("shouldTranslate") is False or entry.get("extractionState") == "stale":
            continue
        localization = entry.get("localizations", {}).get(LANGUAGE)
        cases = units(localization)
        if not cases:
            found.append(f"{name}: {json.dumps(key, ensure_ascii=False)} has no Turkish")
        elif any(case.get("state") != "translated" or not case.get("value") for case in cases):
            found.append(f"{name}: {json.dumps(key, ensure_ascii=False)} has Turkish that is not translated yet")
    return found


def main() -> int:
    found = []
    for name in catalogs(ROOT):
        found += findings(name, json.loads((ROOT / name).read_text(encoding="utf-8")))
    for finding in found:
        print(finding)
    if found:
        print(f"{len(found)} strings need Turkish (README.md, Strings)")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
