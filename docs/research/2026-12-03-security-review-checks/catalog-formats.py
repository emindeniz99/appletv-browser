"""A second look at the String Catalogs, apart from scripts/l10n/l10n.py: every language's text of
every string, its plural cases too, has the format arguments of its English text (the same types
at the same positions), and no translation holds markup its English lacks. For
docs/audits/2026-12-03-review-since-1116.md. Run: run.sh.
"""

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[3]
CATALOGS = ("Localizable", "AppShortcuts", "InfoPlist")
SPEC = re.compile(
    r"%(?:(\d+)\$)?[-+ 0#']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfeEgGcCsSpaAF%])"
    r"|%#@([A-Za-z0-9_]+)@")
MARKUP = re.compile(r"<[a-zA-Z/!]|&[a-z]+;|javascript:")


def arguments(text):
    """{position: type} of a format string; an unnumbered argument takes the next position."""
    found, position = {}, 0
    for match in SPEC.finditer(text):
        if match.group(4):
            position += 1
            found[position] = "#" + match.group(4)
        elif match.group(3) != "%":
            position += 1
            found[int(match.group(1)) if match.group(1) else position] = (match.group(2) or "") + match.group(3)
    return found


def units(localization, where=""):
    """Every text of one language's entry: its string, and each variation's and substitution's."""
    if "stringUnit" in localization:
        yield where, localization["stringUnit"].get("value", "")
    for kind, cases in (localization.get("variations") or {}).items():
        for case, inner in cases.items():
            yield from units(inner, f"{where}{kind}.{case}")
    for name, inner in (localization.get("substitutions") or {}).items():
        yield from units(inner, f"{where}sub.{name}.")


def main():
    values = problems = 0
    for name in CATALOGS:
        doc = json.loads((ROOT / f"Browser/Resources/{name}.xcstrings").read_text(encoding="utf-8"))
        source = doc.get("sourceLanguage", "en")
        for key, entry in doc["strings"].items():
            localizations = entry.get("localizations", {})
            english = dict(units(localizations.get(source, {})))
            for lang, localization in localizations.items():
                for where, text in units(localization):
                    values += 1
                    # A plural case compares with English's case of that kind, else its plain text.
                    kind = where.split(".")[0]
                    like = [t for w, t in english.items() if w.split(".")[0] == kind]
                    base = like[-1] if like else english.get("", key)
                    if arguments(text) != arguments(base):
                        problems += 1
                        print(f"{name} [{lang}] {key[:60]!r}: format arguments differ from English")
                    if MARKUP.search(text) and not MARKUP.search(base):
                        problems += 1
                        print(f"{name} [{lang}] {key[:60]!r}: markup English lacks")
    print(f"catalogs: {values} texts, {problems} problems")


main()
