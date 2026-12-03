"""Prints what Apple's own apps say for an English string, in the app's twelve languages.

    python -I apple_strings.py "<regular expression for the whole English value>" <bundle> ...

Reads every en.lproj/*.strings and *.loctable under each bundle and prints one JSON line per match:
the file, the key and each language's value. Used for the Apple TV app's Skip Intro and Next Episode
(/System/Applications/TV.app, /System/Library/PrivateFrameworks/VideosUI.framework) and Safari's
Favorites, Favorites bar, Privacy and Cookies (/System/Library/PrivateFrameworks/Safari.framework).
macOS keeps Brazilian Portuguese in pt.lproj and Simplified Chinese in zh_CN. Standard library only.
"""

import json
import pathlib
import plistlib
import re
import sys

LANGS = ["en", "en_GB", "tr", "de", "fr", "es", "it", "pt", "pt_BR", "nl", "ru", "ja", "ko", "zh_CN"]


def load(path):
    try:
        with open(path, "rb") as f:
            value = plistlib.load(f)
        return value if isinstance(value, dict) else {}
    except Exception:
        return {}


def main(pattern, roots):
    wanted = re.compile(pattern, re.I)
    for root in map(pathlib.Path, roots):
        for english in root.rglob("en.lproj"):
            for source in english.glob("*.strings"):
                for key, value in load(source).items():
                    if isinstance(value, str) and wanted.fullmatch(value):
                        row = {"file": str(source.relative_to(root.parent)), "key": key}
                        for lang in LANGS:
                            other = load(english.parent / f"{lang}.lproj" / source.name).get(key)
                            if isinstance(other, str):
                                row[lang] = other
                        print(json.dumps(row, ensure_ascii=False))
        for table in root.rglob("*.loctable"):
            data = load(table)
            for key, value in (data.get("en") or {}).items():
                if isinstance(value, str) and wanted.fullmatch(value):
                    row = {"file": str(table.relative_to(root.parent)), "key": key}
                    row.update({lang: data[lang][key] for lang in LANGS if isinstance((data.get(lang) or {}).get(key), str)})
                    print(json.dumps(row, ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
