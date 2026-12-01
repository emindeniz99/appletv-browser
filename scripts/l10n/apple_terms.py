"""How Apple itself translates an English term: searches the localized strings on this Mac.

The glossary (l10n/glossary/<lang>.md) takes Apple's own words where Apple has one: Safari's
("Reader", "Find on Page") and, while a tvOS simulator runtime is mounted (any booted tvOS
simulator mounts it), tvOS's Settings and system apps. This reads the .strings and .loctable
files of those bundles and prints every translation of each term, the commonest first, with the
bundle it came from.

    python -I scripts/l10n/apple_terms.py <lang> "Find on Page" "Reader" ...   (mise run l10n:terms -- …)
    python -I scripts/l10n/apple_terms.py <lang> --contains "Remote"           also longer strings

<lang> is the catalog's code (de, pt-BR, zh-Hans); Apple's folders spell some differently
(pt_BR on tvOS and pt on macOS, zh_CN). Standard library only; prints nothing for a term Apple does not use.
"""

import collections
import glob
import pathlib
import plistlib
import sys

ROOTS = [
    "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app",
    "/System/Library/PrivateFrameworks/Safari.framework",
    "/System/Library/PrivateFrameworks/SafariShared.framework",
    "/System/Library/PrivateFrameworks/SafariCore.framework",
]
# tvOS's own apps and their frameworks, inside a mounted simulator runtime: Xcode 27 mounts it as a
# cryptex, older ones under CoreSimulator/Volumes.
RUNTIME = "Library/Developer/CoreSimulator/Profiles/Runtimes/*.simruntime/Contents/Resources/RuntimeRoot"
TVOS = [f"/private/var/run/com.apple.security.cryptexd/mnt/com.apple.AppleTVOS.SimulatorRuntime-*/{RUNTIME}",
        f"/Library/Developer/CoreSimulator/Volumes/tvOS_*/{RUNTIME}"]
TVOS_PARTS = ["Applications/*.app", "System/Library/PrivateFrameworks/TV*.framework",
              "System/Library/PrivateFrameworks/PineBoard*.framework"]
# Apple's folder names where they differ from the catalog's code. macOS keeps Brazilian Portuguese
# in pt.lproj (European is pt_PT.lproj); tvOS writes pt_BR.
FOLDERS = {"pt-BR": ["pt_BR", "pt-BR", "pt"], "zh-Hans": ["zh_CN", "zh-Hans", "zh_Hans"]}


def folders(lang):
    return FOLDERS.get(lang, [lang])


def load(path):
    try:
        with open(path, "rb") as f:
            value = plistlib.load(f)
        return value if isinstance(value, dict) else {}
    except Exception:
        return {}


def pairs(root, lang):
    """(English, translation, bundle) for every key both languages have."""
    root = pathlib.Path(root)
    for english_dir in list(root.rglob("en.lproj")) + list(root.rglob("Base.lproj")):
        for name in folders(lang):
            other = english_dir.parent / f"{name}.lproj"
            if not other.is_dir():
                continue
            for source in english_dir.glob("*.strings"):
                english, translated = load(source), load(other / source.name)
                for key, value in english.items():
                    if isinstance(value, str) and isinstance(translated.get(key), str):
                        yield value, translated[key], root.name
    for table in root.rglob("*.loctable"):
        data = load(table)
        english = data.get("en") or data.get("Base") or {}
        translated = next((data[n] for n in folders(lang) if n in data), {})
        for key, value in english.items():
            if isinstance(value, str) and isinstance(translated.get(key), str):
                yield value, translated[key], root.name


def roots():
    found = [r for r in ROOTS if pathlib.Path(r).exists()]
    for runtime in [r for pattern in TVOS for r in glob.glob(pattern)][:1]:
        for part in TVOS_PARTS:
            found += glob.glob(f"{runtime}/{part}")
    return found


def main(argv):
    if len(argv) < 3:
        print(__doc__.strip().splitlines()[-6], file=sys.stderr)
        return 2
    lang, terms = argv[1], argv[2:]
    contains = terms[:1] == ["--contains"]
    terms = [t.lower() for t in (terms[1:] if contains else terms)]
    searched = roots()
    if not any("RuntimeRoot" in r for r in searched):
        print("(no tvOS runtime mounted: Safari's terms only; boot a tvOS simulator for tvOS's)", file=sys.stderr)
    found = {term: collections.Counter() for term in terms}
    for root in searched:
        for english, translated, bundle in pairs(root, lang):
            text = english.lower()
            for term in terms:
                if text == term or (contains and term in text):
                    found[term][(english, translated, bundle)] += 1
    for term, hits in found.items():
        print(f"{term}:")
        for (english, translated, bundle), count in hits.most_common(12):
            shown = english if contains else ""
            print(f"  {translated!r}  ×{count}  {bundle}  {shown!r}" if shown else f"  {translated!r}  ×{count}  {bundle}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
