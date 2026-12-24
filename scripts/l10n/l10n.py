"""Translations of everything the app and the phone remote show (docs/localization.md).

The text lives in five places: the three String Catalogs (Localizable, AppShortcuts for the Siri
phrases, InfoPlist), the phone panel's tables (PhonePanel/src/strings.ts for English,
PhonePanel/src/languages/<lang>.ts for each other language) and the loader's (Loader/src/loader.ts
for English, Loader/src/languages/<lang>.ts). A translator works on one file, l10n/<lang>.json,
which holds every string with its English, its Turkish and the developer's comment side by side,
so translators of different languages never edit the same file. `merge` then writes that file
into the five places.

    python -I scripts/l10n/l10n.py export <lang> [--missing]   write l10n/<lang>.json (keeps its answers)
    python -I scripts/l10n/l10n.py todo <lang> [--count N]      the next N untranslated entries, compact
    python -I scripts/l10n/l10n.py fill <lang> <answers.json>   put {"<id>": "<text>"} into l10n/<lang>.json
    python -I scripts/l10n/l10n.py validate [--warnings]        every shipped language; exit 1 on an error
    python -I scripts/l10n/l10n.py validate --file l10n/<lang>.json [--warnings]
    python -I scripts/l10n/l10n.py merge <lang>                 l10n/<lang>.json into the five places

The shipped languages are the project's knownRegions. `validate` (mise run lint:strings) fails
when a string of any of them is missing, empty or not marked translated, when its format
specifiers (%@, %lld, %1$@), `${...}` or `{0}` placeholders differ from English, or when its
plural cases are not exactly its language's CLDR categories, when a label is wider than the
place that draws it on one line (TIGHT, measured with measure.swift), when the README does not
name a shipped language, or when a shipped language has no file of words matched on pages
(PAGE_WORDS/<lang>.json) with every list English's has and a source for each. It warns when a
translation is the English text where Turkish has its own.
Standard library only; the width check runs measure.swift with xcrun swift (validate takes about 0.5 s).
"""

import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PROJECT = "Browser.xcodeproj/project.pbxproj"
WORK = "l10n"
# The words the app matches on pages, in bookmarks files and in Siri's text, one file per language
# (BrowserCore's PageWords.swift; docs/localization.md, Words matched on pages).
PAGE_WORDS = "Packages/BrowserCore/Sources/BrowserCore/PageWords"

# Each language's plural categories (CLDR, as ICU 78 in macOS 27 reports them; the tests compare
# this with the system's ICU). A plural variation must have exactly these cases: one missing shows
# the "other" text for its numbers, and Xcode counts the string as not translated.
PLURALS = {
    "en": {"one", "other"},
    "tr": {"one", "other"},
    "de": {"one", "other"},
    "nl": {"one", "other"},
    "fr": {"one", "many", "other"},
    "es": {"one", "many", "other"},
    "it": {"one", "many", "other"},
    "pt-BR": {"one", "many", "other"},
    "ru": {"one", "few", "many", "other"},
    "ja": {"other"},
    "ko": {"other"},
    "zh-Hans": {"other"},
}
NAMES = {
    "en": "English", "tr": "Turkish", "de": "German", "nl": "Dutch", "fr": "French", "es": "Spanish",
    "it": "Italian", "pt-BR": "Portuguese (Brazil)", "ru": "Russian", "ja": "Japanese", "ko": "Korean",
    "zh-Hans": "Chinese (Simplified)",
}

# The tables outside the catalogs: English in `source` between `opening` and the next "\n};",
# every other language in `folder/<lang>.ts`, which `merge` writes.
TABLES = {
    "PhonePanel": {
        "source": "Packages/BrowserCore/PhonePanel/src/strings.ts",
        "opening": "const en = {",
        "folder": "Packages/BrowserCore/PhonePanel/src/languages",
        "type": "Record<Key, Text>",
        "imports": "import type { Key, Text } from '../strings';\n\n",
        "about": "The phone remote's panel",
        "english": "`en` in ../strings.ts",
    },
    "Loader": {
        "source": "Packages/BrowserCore/Loader/src/loader.ts",
        "opening": "const EN = {",
        "folder": "Packages/BrowserCore/Loader/src/languages",
        "type": "Record<string, string>",
        "imports": "",
        "about": "The phone remote's loader",
        "english": "`EN` in ../loader.ts",
    },
}

SPEC = re.compile(
    r"%(?:(\d+)\$)?[-+ 0#']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfeEgGcCsSpaAF%])")
BRACES = re.compile(r"\$\{[^}]*\}|(?<!\$)\{\d+\}")
LETTERS = re.compile(r"[^\W\d_]")
# There is no length warning. It warned when a translation took 1.5 times the characters of English
# and Turkish, and on screen it flagged nothing that was cut (91 ordinary Japanese strings among its
# hundreds) and missed what was. What cuts is a fixed width, which the width check measures (TIGHT).

# Labels drawn on one line in a fixed width, with the points their text has: the room the layout
# code leaves it, checked against the tvOS 27.2 simulator, where the German pilot's cut strings and
# the ones that fit fall on either side (docs/localization.md, Known layout limits). The page menu's
# names may shrink to 80% before they are cut, so their limit is the room divided by 0.8. Each label
# is measured in SF at Medium by scripts/l10n/measure.swift; a count is measured as SAMPLE_COUNT.
PAGE_MENU = 400 / 0.8  # 536 pt rows, less padding, the checkmark and symbol columns and the gaps
PAGE_MENU_DISCLOSURE = 371 / 0.8  # a row that also draws the chevron
PAGE_MENU_HALF = 148 / 0.8  # Top and Bottom, half a row each
ADDRESS = 355.0  # beside the open sidebar the field is 442 pt: its padding and the magnifier go
BODY = 29
SAMPLE_COUNT = "100"
TIGHT = {
    ("Localizable", key): (BODY, PAGE_MENU, "a page menu row")
    for key in ["Show Reader", "Hide Reader", "Read Aloud", "Pause Reading", "Resume Reading", "Show Hidden Items",
                "Hide Distracting Items", "Clear Overlays", "Find on Page", "Block Ads on This Site",
                "Request Desktop Website", "Skip Intro", "Skip Recap", "Skip Ad", "Next Episode",
                "Allow Redirects on This Site", "Allow This Website"]
}
TIGHT |= {
    ("Localizable", key): (BODY, PAGE_MENU_DISCLOSURE, "a page menu row with a chevron")
    for key in ["pageMenu.dark", "Theme", "Pointer Mode", "Website Settings"]
}
TIGHT |= {("Localizable", key): (BODY, PAGE_MENU_HALF, "half a page menu row") for key in ["Top", "Bottom"]}
TIGHT[("Localizable", "Search or enter website")] = (BODY, ADDRESS, "the address field beside the sidebar")
MEASURE = pathlib.Path(__file__).with_name("measure.swift")

# A count turned into text before the catalog sees it: `String(localized: "\(rules.formatted()) rules")`
# is the key "%@ rules", with no number to choose a plural form by. The number itself is the key
# "%lld rules", whose forms the catalog picks ("1 Regel", "5 правил"), and String(localized:) still
# groups its digits by the locale ("12.345 Regeln", "12 345 правил"; measured 2026-12-03 against the
# compiled catalog). A date keeps its style: `.formatted(date:time:)` is not a count.
CODE = ["Browser", "TopShelf"]
LOCALIZED = re.compile(r'(?:\blocalized:\s*|\bText\(\s*)"((?:[^"\\\n]|\\.)*)"')


class Unsupported(Exception):
    """A source shape this tool does not read (substitutions, nested variations): fail, never guess."""


# ---- Reading the sources ------------------------------------------------------------------------


def catalogs(root):
    """Every committed String Catalog, by name ("Localizable"): the lint checks what is committed."""
    listed = subprocess.run(["git", "-C", str(root), "ls-files", "*.xcstrings"], capture_output=True, text=True,
                            check=True)
    return {pathlib.PurePath(p).stem: p for p in listed.stdout.splitlines() if p}


def unit_value(loc, where, key):
    """A localization as (value, translated): a string, or {"plural": {case: text}}."""
    if "substitutions" in loc:
        raise Unsupported(f"{where}: {key!r} uses substitutions; teach scripts/l10n/l10n.py to read them")
    if "stringUnit" in loc:
        unit = loc["stringUnit"]
        return unit.get("value", ""), unit.get("state") == "translated"
    variations = loc.get("variations")
    if variations:
        if len(variations) != 1:
            raise Unsupported(f"{where}: {key!r} varies by {sorted(variations)} at once")
        kind, cases = next(iter(variations.items()))
        out, done = {}, True
        for case, sub in cases.items():
            if "stringUnit" not in sub:
                raise Unsupported(f"{where}: {key!r} has nested variations")
            out[case] = sub["stringUnit"].get("value", "")
            done = done and sub["stringUnit"].get("state") == "translated"
        return {kind: out}, done
    return "", False


def localization(value):
    """What a catalog holds for `value`, marked translated."""
    if isinstance(value, str):
        return {"stringUnit": {"state": "translated", "value": value}}
    kind, cases = next(iter(value.items()))
    return {"variations": {kind: {case: {"stringUnit": {"state": "translated", "value": text}}
                                  for case, text in cases.items()}}}


def catalog_entries(where, doc):
    entries = []
    for key, item in doc.get("strings", {}).items():
        if item.get("shouldTranslate") is False or item.get("extractionState") == "stale":
            continue
        values, done = {}, {}
        for lang, loc in item.get("localizations", {}).items():
            values[lang], done[lang] = unit_value(loc, where, key)
        values.setdefault("en", key)
        done["en"] = True
        entry = {"where": where, "key": key, "values": values, "done": done}
        if item.get("comment"):
            entry["comment"] = item["comment"]
        entries.append(entry)
    return entries


JS_STRING = re.compile(r"""'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*\"""")
# A count's forms on one line of the English table: `{ one: '{0} page', other: '{0} pages' }`.
JS_FORMS = re.compile(r"\{\s*((?:[a-z]+\s*:\s*(?:'(?:[^'\\]|\\.)*'|\"(?:[^\"\\]|\\.)*\")\s*,?\s*)+)\}")
JS_FORM = re.compile(r"""([a-z]+)\s*:\s*('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""")
TABLE_LINE = re.compile(r"""^\s+(?:'([^']+)'|"([^"]+)"|([A-Za-z_$][\w$]*))\s*:\s*(.*?),?\s*$""")


def js_string(literal, where, key):
    if not JS_STRING.fullmatch(literal):
        raise Unsupported(f"{where}: {key} is not one quoted string ({literal[:40]}); keep each value one literal")
    body = literal[1:-1]
    escapes = {"n": "\n", "t": "\t", "\\": "\\", "'": "'", '"': '"'}

    def unescape(match):
        text = match.group(1)
        if text in escapes:
            return escapes[text]
        if text.startswith("u{"):
            return chr(int(text[2:-1], 16))
        if text.startswith("u"):
            return chr(int(text[1:], 16))
        raise Unsupported(f"{where}: {key} has the escape \\{text}")

    return re.sub(r"\\(u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|.)", unescape, body)


def english_table(where, text, opening):
    """The English table's keys, values and section comments, in order."""
    start = text.index(opening) + len(opening)
    end = text.index("\n};", start)
    rows, comment, previous_was_comment = [], None, False
    for line in text[start:end].splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.startswith("//"):
            note = stripped[2:].strip()
            comment = f"{comment} {note}" if comment and previous_was_comment else note
            previous_was_comment = True
            continue
        previous_was_comment = False
        match = TABLE_LINE.match(line)
        if not match:
            raise Unsupported(f"{where}: cannot read this line of the English table: {line.strip()[:60]}")
        key = match.group(1) or match.group(2) or match.group(3)
        rows.append((key, js_value(match.group(4), where, key), comment))
    return rows


def js_value(literal, where, key):
    """One quoted string, or a count's forms ({"plural": {case: text}}) written on its line."""
    forms = JS_FORMS.fullmatch(literal)
    if not forms:
        return js_string(literal, where, key)
    cases_ = {case: js_string(text, where, key) for case, text in JS_FORM.findall(forms.group(1))}
    if set(cases_) != PLURALS["en"]:
        raise Unsupported(f"{where}: {key} has the forms {sorted(cases_)}; English needs exactly one and other")
    return {"plural": cases_}


def from_table(value):
    """A table's value as the catalogs hold it: a count's forms become {"plural": forms}."""
    return {"plural": value} if isinstance(value, dict) else value


def to_table(value):
    """The reverse of from_table: what a table file holds."""
    return value["plural"] if isinstance(value, dict) else value


def translation_file(path):
    """A table `merge` wrote: the JSON object from its `const` line's "{" to the last "};"."""
    text = path.read_text(encoding="utf-8")
    start = re.search(r"^const [^\n]*= \{$", text, re.M)
    if not start:
        raise Unsupported(f"{path.name}: no `const <lang>: … = {{` line")
    return json.loads(text[start.end() - 1:text.rindex("};") + 1])


def table_entries(root, where):
    spec = TABLES[where]
    rows = english_table(where, (root / spec["source"]).read_text(encoding="utf-8"), spec["opening"])
    folder = root / spec["folder"]
    others = {p.stem: translation_file(p) for p in sorted(folder.glob("*.ts")) if p.stem != "index"}
    entries = []
    for key, english, comment in rows:
        values = {"en": english}
        for lang, table in others.items():
            if key in table:
                values[lang] = from_table(table[key])
        entry = {"where": where, "key": key, "values": values, "done": {lang: True for lang in values}}
        if comment:
            entry["comment"] = comment
        entries.append(entry)
    return entries, set(others)


def known_regions(root):
    text = (root / PROJECT).read_text(encoding="utf-8")
    match = re.search(r"knownRegions = \((.*?)\);", text, re.S)
    return [item.strip().strip('"') for item in match.group(1).split(",") if item.strip()]


def shipped(root):
    """The languages the app ships besides English, from knownRegions."""
    return [lang for lang in known_regions(root) if lang not in ("Base", "en")]


def all_entries(root):
    """Every string of every place, and which languages each table has a file for."""
    entries, files = [], {}
    for where, path in catalogs(root).items():
        entries += catalog_entries(where, json.loads((root / path).read_text(encoding="utf-8")))
    for where in TABLES:
        found, files[where] = table_entries(root, where)
        entries += found
    return entries, files


def entry_id(where, key):
    return hashlib.sha1(f"{where}\0{key}".encode()).hexdigest()[:8]


# ---- Checking one translation -------------------------------------------------------------------


def arguments(text):
    """The format arguments as {position: type} and the count of literal %%, or an error."""
    found, literal = [], 0
    for match in SPEC.finditer(text):
        if match.group(3) == "%":
            literal += 1
        else:
            found.append((int(match.group(1)) if match.group(1) else None, (match.group(2) or "") + match.group(3)))
    numbered = [f for f in found if f[0] is not None]
    if numbered and len(numbered) != len(found):
        return None, literal, "mixes numbered (%1$@) and plain (%@) specifiers"
    mapping = {}
    for index, (position, kind) in enumerate(found):
        position = position or index + 1
        if mapping.get(position, kind) != kind:
            return None, literal, f"gives argument {position} two types"
        mapping[position] = kind
    return mapping, literal, None


def spell(mapping):
    return ", ".join(f"%{p}${k}" for p, k in sorted(mapping.items())) or "none"


def text_findings(english, turkish, text, lang):
    """Errors and warnings for one text (a string, or one plural case) against its English."""
    errors, warnings = [], []
    if not text.strip():
        return ["is empty"], []
    wanted, wanted_literal, _ = arguments(english)
    if wanted or wanted_literal:
        got, got_literal, problem = arguments(text)
        if problem:
            errors.append(problem)
        elif got != wanted:
            errors.append(f"has format arguments {spell(got)} where English has {spell(wanted)}"
                          " (to reorder, number them: %1$@, %2$lld)")
        elif got_literal != wanted_literal:
            errors.append(f"has {got_literal} literal %% where English has {wanted_literal}")
    if sorted(BRACES.findall(text)) != sorted(BRACES.findall(english)):
        errors.append(f"has placeholders {sorted(BRACES.findall(text))} where English has "
                      f"{sorted(BRACES.findall(english))} (never translate them)")
    return errors, warnings


def words(value):
    """A value's text without its specifiers and placeholders: "%lld%%" has no word to translate."""
    return " ".join(BRACES.sub(" ", SPEC.sub(" ", text)) for text in cases(value).values())


def cases(value):
    """A value's texts by case: {"": text} for a plain string."""
    if isinstance(value, str):
        return {"": value}
    return next(iter(value.values()))


def findings(english, turkish, value, lang):
    """Errors and warnings for one language's value of one string."""
    if value is None or value == "":
        return ["is missing"], []
    if not isinstance(value, (str, dict)) or (isinstance(value, dict) and len(value) != 1):
        return ["is neither a text nor one variation ({\"plural\": {...}})"], []
    errors, warnings = [], []
    if isinstance(value, dict):
        kind, got = next(iter(value.items()))
        if not isinstance(got, dict) or not all(isinstance(t, str) for t in got.values()):
            return [f"has a {kind} variation that is not {{case: text}}"], []
        if kind == "plural":
            if lang not in PLURALS:
                return [f"has plural cases, but scripts/l10n/l10n.py knows no plural rule for {lang} (add it to PLURALS)"], []
            if set(got) != PLURALS[lang]:
                errors.append(f"has plural cases {sorted(got)}; {lang} needs exactly {sorted(PLURALS[lang])}")
        elif not isinstance(english, dict) or kind not in english or set(got) != set(english[kind]):
            errors.append(f"varies by {kind} unlike English")
    elif isinstance(english, dict):
        kind = next(iter(english))
        if kind != "plural" or len(PLURALS.get(lang, ())) != 1:
            errors.append(f"is one text where English varies by {kind}")
    english_cases, turkish_cases = cases(english), cases(turkish) if turkish is not None else {}
    for case, text in cases(value).items():
        source = english_cases.get(case) or english_cases.get("other") or next(iter(english_cases.values()))
        other = turkish_cases.get(case) or turkish_cases.get("other") or (turkish if isinstance(turkish, str) else None)
        e, w = text_findings(source, other, text, lang)
        errors += [f"({case}) {x}" if case else x for x in e]
        warnings += [f"({case}) {x}" if case else x for x in w]
    if lang not in ("en", "tr") and value == english and turkish not in (None, english) and \
            LETTERS.search(words(english)):
        warnings.append("is the English text, where Turkish has its own")
    return errors, warnings


def points(texts):
    """The width in points of each (size, text), from one run of measure.swift."""
    if not texts:
        return []
    lines = "".join(f"{size}\t{text.replace(chr(10), chr(92) + 'n')}\n" for size, text in texts)
    out = subprocess.run(["xcrun", "swift", str(MEASURE), "-"], input=lines, capture_output=True, text=True,
                         check=True).stdout.split()
    if len(out) != len(texts):
        raise Unsupported(f"measure.swift answered {len(out)} widths for {len(texts)} labels")
    return [float(width_) for width_ in out]


def width_findings(items):
    """Errors for the tight labels among `items`, each (entry, lang, value) with entry's where and key."""
    texts, owners = [], []
    for entry, lang, value in items:
        tight = TIGHT.get((entry["where"], entry["key"]))
        if tight is None or value is None:
            continue
        size, room, place = tight
        for case, text in cases(value).items():
            sample = re.sub(r"%(\d+\$)?lld", SAMPLE_COUNT, text)
            texts.append((size, sample))
            owners.append((entry, lang, case, room, place))
    errors = []
    for (entry, lang, case, room, place), measured in zip(owners, points(texts)):
        if measured > room:
            what = f" ({case})" if case else ""
            errors.append(f"{label(entry)} [{lang}]{what} is {measured:.0f} pt wide; {place} holds {room:.0f} "
                          "(docs/localization.md, Known layout limits)")
    return errors


def label(entry):
    return f"{entry['where']}: {json.dumps(entry['key'], ensure_ascii=False)}"


# ---- validate -----------------------------------------------------------------------------------


DEFAULT_CLAIM = re.compile(r"\(default\)", re.IGNORECASE)


def validate_sources(root):
    """Errors and warnings for every shipped language in every place."""
    languages = shipped(root)
    entries, files = all_entries(root)
    errors, warnings = [], []
    present = {lang for entry in entries for lang in entry["values"]}
    for lang in sorted(present - set(languages) - {"en"}):
        errors.append(f"{lang} has strings but is not in {PROJECT}'s knownRegions (merge adds it)")
    for where, langs in files.items():
        for lang in sorted(langs - set(languages)):
            errors.append(f"{where} has languages/{lang}.ts but {lang} is not in knownRegions")
    # A choice whose name says "(default)" is a claim nothing checks: Webby's "Apple TV (default)"
    # named one user agent while Settings registered another (2026-12-07). Name the choice alone,
    # or show the real default as "Default (%@)" filled from the setting.
    for entry in entries:
        english = entry["values"].get("en")
        texts = [english] if isinstance(english, str) else list((english or {}).values())
        if any(isinstance(t, str) and DEFAULT_CLAIM.search(t) for t in texts):
            errors.append(f"{label(entry)} says \"(default)\"; nothing checks that claim, so name the choice "
                          "alone or use \"Default (%@)\" filled from the setting")
    for lang in languages:
        name = NAMES.get(lang, lang)
        for where, langs in files.items():
            if lang not in langs:
                errors.append(f"{where} has no {name}: {TABLES[where]['folder']}/{lang}.ts (merge writes it)")
        for entry in entries:
            if entry["where"] in files and lang not in files[entry["where"]]:
                continue
            value = entry["values"].get(lang)
            if value is None:
                errors.append(f"{label(entry)} has no {name}")
                continue
            e, w = findings(entry["values"]["en"], entry["values"].get("tr"), value, lang)
            if not entry["done"].get(lang, True):
                e = ["is not marked translated"] + e
            errors += [f"{label(entry)} [{lang}] {x}" for x in e]
            warnings += [f"{label(entry)} [{lang}] {x}" for x in w]
    errors += width_findings([(entry, lang, entry["values"].get(lang)) for entry in entries
                              for lang in ["en"] + languages])
    errors += readme_findings(root, languages)
    errors += formatted_count_findings(root)
    errors += page_words_findings(root, languages)
    errors += settings_path_errors(root, entries)
    return errors, warnings


# ---- Places on the TV that the phone's and the TV's text names -----------------------------------

# The phone's "Not paired" page told people to "open the menu, choose Phone Remote" for months after
# the TV's menu was gone (docs/bugs/2026-12-16-unpaired-page-names-a-removed-menu.md), and the TV's
# own text still sent people to "Settings > Userscripts" after Userscripts became a row of General
# (docs/bugs/2026-12-17-tv-text-names-moved-settings-pages.md). Each Settings path the panel, the
# loader or the app's Localizable catalog names is held to the app's code: the first name is a page
# of SettingsPage, every later one a label the app shows, and each language names the same labels as
# the app does in that language. A path in the same sentence as "the Apple TV's" is tvOS's own
# Settings app ("the Apple TV's Settings > Accessibility"), which the app does not draw. A path from
# Website Settings, the panel the page menu opens, names that panel and rows the app shows.
SETTINGS_VIEW = "Browser/UI/SettingsView.swift"
SETTINGS_PATH = re.compile(r"\b(Website )?Settings(?=\s*>)")
PATH_STEP = re.compile(r"\s*>\s*")
# The text whose Settings paths are checked: the phone's tables and the app's own strings.
PATH_TEXTS = set(TABLES) | {"Localizable"}
SYSTEM_SETTINGS = re.compile(r"Apple TV[’']s\b[^.]*$")
# A name the app fills in ends a path: "Turn it on in Settings > General > Extensions > %@."
FORMAT_STEP = re.compile(r"%(\d+\$)?(@|l{0,2}[dfu])")
# Places the TV no longer has, with where they went.
REMOVED_PLACES = [
    (re.compile(r"(?<!page )\bthe menu\b|\bthe TV[’']s menu\b", re.IGNORECASE),
     "names the TV's menu, which went in design stage 6d (docs/engine.md, The old menu and where its "
     "buttons went): name the Settings path instead, as Settings > Phone Remote > Pair a Phone"),
    # "Reset This Site" and "Block Ads on This Site" are buttons, and mean the site.
    (re.compile(r"\b[Ii]n This Site\b|\bThis Site\s*(?:>|can\b|choices\b)"),
     "names This Site, the panel called Website Settings since the page menu came on 2026-11-14 "
     "(docs/bugs/2026-12-23-text-names-this-site-now-website-settings.md)"),
]


def settings_pages(root):
    """The titles of the TV's Settings pages, from `SettingsPage.title` in the app."""
    text = (root / SETTINGS_VIEW).read_text(encoding="utf-8")
    block = re.search(r"enum SettingsPage\b.*?var title: LocalizedStringKey \{(.*?)\n    \}", text, re.S)
    if not block:
        raise Unsupported(f"{SETTINGS_VIEW}: no SettingsPage.title; teach scripts/l10n/l10n.py where the pages are")
    return set(re.findall(r'case [^:]+: "([^"]+)"', block.group(1)))


def settings_paths(english, pages, labels):
    """The Settings paths one English text names, each as its list of names, and its errors."""
    paths, errors = [], []
    for match in SETTINGS_PATH.finditer(english):
        if SYSTEM_SETTINGS.search(english[:match.start()]):
            continue
        rest, names, path = english[match.end():], pages, []
        if match.group(1):
            names, path = labels, ["Website Settings"]
        while step := PATH_STEP.match(rest):
            rest = rest[step.end():]
            if path and FORMAT_STEP.match(rest):
                break
            name = max((n for n in names if rest.startswith(n) and not rest[len(n):len(n) + 1].isalnum()),
                       key=len, default=None)
            if name is None:
                shown = rest[:40] + ("…" if len(rest) > 40 else "")
                errors.append(f"says Settings > {' > '.join(path + [shown])}, but "
                              + ("that is not one of the pages of Settings (SettingsPage in "
                                 f"{SETTINGS_VIEW})" if not path else "that names no row the app shows"))
                break
            path.append(name)
            rest, names = rest[len(name):], labels
        if path:
            paths.append(path)
    return paths, errors


def settings_path_findings(entries, pages):
    """Errors for the panel's, the loader's and the app's text that names a place on the TV that is not
    there."""
    labels = {}
    for entry in entries:
        if entry["where"] == "Localizable" and isinstance(entry["values"].get("en"), str):
            labels.setdefault(entry["values"]["en"], entry["values"])
    errors = []
    for entry in entries:
        if entry["where"] not in PATH_TEXTS:
            continue
        english = entry["values"].get("en")
        texts = [english] if isinstance(english, str) else list(next(iter((english or {}).values()), {}).values())
        for text in texts:
            for pattern, why in REMOVED_PLACES:
                if pattern.search(text):
                    errors.append(f"{label(entry)} {why}")
            paths, found = settings_paths(text, pages, set(labels))
            errors += [f"{label(entry)} {x}" for x in found]
            for lang, value in entry["values"].items():
                translated = value if isinstance(value, str) else " ".join(next(iter(value.values())).values())
                for name in [n for path in paths for n in path]:
                    own = labels.get(name, {}).get(lang)
                    if lang != "en" and own and own not in translated:
                        errors.append(f"{label(entry)} [{lang}] does not name {own!r}, the app's {lang} for "
                                      f"{name!r} in the path English names")
    return errors


def settings_path_errors(root, entries):
    """settings_path_findings for the repository; the pages are read only when some text names a path."""
    if not any(e["where"] in PATH_TEXTS and SETTINGS_PATH.search(json.dumps(e["values"].get("en"))) for e in entries):
        return settings_path_findings(entries, set())
    return settings_path_findings(entries, settings_pages(root))


def interpolations(literal):
    """The expressions of the `\\(…)` interpolations in a Swift string literal's text."""
    found, start = [], literal.find("\\(")
    while start >= 0:
        depth, end = 0, start + 1
        while end < len(literal):
            depth += {"(": 1, ")": -1}.get(literal[end], 0)
            if depth == 0:
                break
            end += 1
        found.append(literal[start + 2:end])
        start = literal.find("\\(", end)
    return found


def formatted_count_findings(root):
    """A localized string in the app's code that interpolates `….formatted()`: a count formatted
    to text, whose plural form the catalog cannot choose."""
    errors = []
    for folder in CODE:
        for path in sorted((root / folder).rglob("*.swift")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if any(expression.rstrip().endswith(".formatted()") for literal in LOCALIZED.findall(line)
                       for expression in interpolations(literal)):
                    errors.append(f"{path.relative_to(root)}:{number} formats a count before the catalog sees it, "
                                  "so no plural form can be chosen: interpolate the number, which "
                                  "String(localized:) groups by the locale (docs/localization.md, Counts)")
    return errors


def page_words_findings(root, languages):
    """English and each shipped language have PAGE_WORDS/<lang>.json, with English's lists, each a list of
    words, and a source for every list ("none: ..." for an empty one). A file for a language that is not
    shipped is an error too, so the folder and knownRegions cannot drift apart."""
    folder = root / PAGE_WORDS
    where = f"{PAGE_WORDS}/"
    english = folder / "en.json"
    if not english.exists():
        return [f"{where}en.json is missing: the English words matched on pages (docs/localization.md)"]
    errors = []
    try:
        lists = [k for k in json.loads(english.read_text(encoding="utf-8")) if k not in ("language", "sources")]
    except ValueError as error:
        return [f"{where}en.json is not JSON: {error}"]
    wanted = ["en"] + languages
    for path in sorted(folder.glob("*.json")):
        if path.stem not in wanted:
            errors.append(f"{where}{path.name} is for {path.stem}, which is not in knownRegions")
    for lang in wanted:
        path = folder / f"{lang}.json"
        name = NAMES.get(lang, lang)
        if not path.exists():
            errors.append(f"{where} has no {name}: write {lang}.json from en.json, each word from a source "
                          "(docs/localization.md, A new language)")
            continue
        try:
            words = json.loads(path.read_text(encoding="utf-8"))
        except ValueError as error:
            errors.append(f"{where}{path.name} is not JSON: {error}")
            continue
        if words.get("language") != lang:
            errors.append(f"{where}{path.name} says it is {words.get('language')!r}")
        sources = words.get("sources") or {}
        for key in lists:
            value = words.get(key)
            if not isinstance(value, list) or not all(isinstance(w, str) and w.strip() for w in value):
                errors.append(f"{where}{path.name} has no list {key} of words ([] when none is confirmed)")
            if not str(sources.get(key, "")).strip():
                errors.append(f"{where}{path.name} gives no source for {key} (or, for an empty list, why)")
        for key in sorted(set(words) - set(lists) - {"language", "sources"}):
            errors.append(f"{where}{path.name} has {key}, which en.json does not")
    return errors


def readme_findings(root, languages):
    """The README names each shipped language twice, in its first paragraph and its Strings section.
    Lines are joined first, so a name the paragraph wraps ("Portuguese\n(Brazil)") still counts."""
    path = root / "README.md"
    if not path.exists():
        return []
    text = " ".join(path.read_text(encoding="utf-8").split())
    return [f"README.md does not name {NAMES.get(lang, lang)} in both its first paragraph and its Strings section "
            f"(found {text.count(NAMES.get(lang, lang))}; docs/localization.md, A new language)"
            for lang in languages if text.count(NAMES.get(lang, lang)) < 2]


def validate_file(root, path):
    """Errors and warnings for one work file, before it is merged."""
    work = json.loads(path.read_text(encoding="utf-8"))
    lang = work["language"]
    errors, warnings = [], []
    if lang not in PLURALS:
        errors.append(f"scripts/l10n/l10n.py knows no plural rule for {lang}: add it to PLURALS and NAMES")
    current = {entry_id(e["where"], e["key"]): e for e in all_entries(root)[0]}
    seen, answered = set(), []
    for item in work["strings"]:
        seen.add(item["id"])
        entry = current.get(item["id"])
        if entry is None:
            warnings.append(f"{item['where']}: {json.dumps(item['key'], ensure_ascii=False)} is no longer in the "
                            "sources; merge skips it")
            continue
        e, w = findings(entry["values"]["en"], entry["values"].get("tr"), item.get(lang), lang)
        errors += [f"{label(entry)} [{item['id']}] {x}" for x in e]
        warnings += [f"{label(entry)} [{item['id']}] {x}" for x in w]
        if not e:
            answered.append((entry, lang, item.get(lang)))
    errors += width_findings(answered)
    if not work.get("missingOnly"):
        for key, entry in current.items():
            if key not in seen and entry["values"].get(lang) is None:
                errors.append(f"{label(entry)} is not in {path.name}: export again (it keeps the answers)")
    return errors, warnings


def report(errors, warnings, show_warnings, what):
    for line in errors:
        print(line)
    if show_warnings:
        for line in warnings:
            print(f"warning: {line}")
    summary = f"{what}: {len(errors)} errors, {len(warnings)} warnings"
    if warnings and not show_warnings:
        summary += " (--warnings lists them)"
    print(summary + (" (docs/localization.md)" if errors else ""))
    return 1 if errors else 0


# ---- export, todo, fill -------------------------------------------------------------------------


def work_path(root, lang):
    return root / WORK / f"{lang}.json"


def dump(value):
    return json.dumps(value, indent=2, ensure_ascii=False) + "\n"


def blank(english, lang):
    """An empty answer of the right shape: plural cases are the language's, not English's."""
    if isinstance(english, dict) and "plural" in english:
        return {"plural": {case: "" for case in sorted(PLURALS[lang])}}
    if isinstance(english, dict):
        kind, cases_ = next(iter(english.items()))
        return {kind: {case: "" for case in cases_}}
    return ""


def export(root, lang, missing_only):
    if lang not in PLURALS:
        raise SystemExit(f"no plural rule known for {lang}: add it to PLURALS and NAMES in scripts/l10n/l10n.py")
    path = work_path(root, lang)
    kept = {}
    if path.exists():
        kept = {item["id"]: item.get(lang) for item in json.loads(path.read_text(encoding="utf-8"))["strings"]}
    items, ids = [], set()
    for entry in all_entries(root)[0]:
        key = entry_id(entry["where"], entry["key"])
        if key in ids:
            raise SystemExit(f"two strings share the id {key}; lengthen entry_id")
        ids.add(key)
        current = entry["values"].get(lang) if entry["done"].get(lang) else None
        answer = kept.get(key) if not empty(kept.get(key)) else current
        if missing_only and current is not None and not empty(current) and key not in kept:
            continue
        item = {"id": key, "where": entry["where"], "key": entry["key"]}
        if entry.get("comment"):
            item["comment"] = entry["comment"]
        item["en"] = entry["values"]["en"]
        if lang != "tr" and "tr" in entry["values"]:
            item["tr"] = entry["values"]["tr"]
        item[lang] = answer if answer is not None else blank(entry["values"]["en"], lang)
        items.append(item)
    work = {"language": lang, "missingOnly": missing_only, "strings": items}
    path.parent.mkdir(exist_ok=True)
    path.write_text(dump(work), encoding="utf-8")
    left = sum(1 for item in items if empty(item[lang]))
    print(f"{path.relative_to(root)}: {len(items)} strings, {left} to translate")


def empty(value):
    if value is None:
        return True
    if isinstance(value, str):
        return not value.strip()
    return any(not t.strip() for t in next(iter(value.values())).values())


def todo(root, lang, count):
    work = json.loads(work_path(root, lang).read_text(encoding="utf-8"))
    left = [item for item in work["strings"] if empty(item.get(lang))]
    for item in left[:count]:
        head = f"[{item['id']}] {item['where']}"
        if item.get("comment"):
            head += f" | {item['comment']}"
        print(head)
        if item["where"] in TABLES or item["key"] != item["en"]:
            print(f"  key: {json.dumps(item['key'], ensure_ascii=False)}")
        for name in ("en", "tr"):
            if name in item:
                print(f"  {name}: {json.dumps(item[name], ensure_ascii=False)}")
        if isinstance(item[lang], dict):
            print(f"  {lang} needs: {json.dumps(item[lang], ensure_ascii=False)}")
    print(f"{len(left)} of {len(work['strings'])} left in {work_path(root, lang).relative_to(root)}")


def fill(root, lang, answers_path):
    path = work_path(root, lang)
    work = json.loads(path.read_text(encoding="utf-8"))
    answers = json.loads(pathlib.Path(answers_path).read_text(encoding="utf-8"))
    by_id = {item["id"]: item for item in work["strings"]}
    unknown = sorted(set(answers) - set(by_id))
    if unknown:
        raise SystemExit(f"unknown ids, nothing written: {', '.join(unknown)}")
    problems = []
    for key, value in answers.items():
        e, _ = findings(by_id[key]["en"], by_id[key].get("tr"), value, lang)
        problems += [f"[{key}] {x}" for x in e]
        by_id[key][lang] = value
    path.write_text(dump(work), encoding="utf-8")
    left = sum(1 for item in work["strings"] if empty(item.get(lang)))
    for line in problems:
        print(line)
    print(f"{len(answers)} answers written, {left} left, {len(problems)} problems")
    return 1 if problems else 0


# ---- merge --------------------------------------------------------------------------------------


def write_if_changed(path, text):
    if path.exists() and path.read_text(encoding="utf-8") == text:
        return False
    path.write_text(text, encoding="utf-8")
    return True


def catalog_dump(doc):
    """The catalog as Xcode writes it (scripts/git/merge-xcstrings.py writes the same)."""
    return json.dumps(doc, indent=2, separators=(",", " : "), ensure_ascii=False, sort_keys=True) + "\n"


def identifier(lang):
    head, *rest = re.split(r"[^A-Za-z0-9]", lang)
    return head + "".join(part[:1].upper() + part[1:] for part in rest)


def table_text(where, lang, table):
    spec = TABLES[where]
    name = identifier(lang)
    body = json.dumps(table, indent=2, ensure_ascii=False)
    return (f"// {spec['about']} in {NAMES.get(lang, lang)}; English is {spec['english']}. The object is JSON:\n"
            "// scripts/l10n/l10n.py reads it, and merge writes it (docs/localization.md).\n"
            f"{spec['imports']}const {name}: {spec['type']} = {body};\n\nexport default {name};\n")


def index_text(where, langs):
    spec = TABLES[where]
    imports = "".join(f"import {identifier(lang)} from './{lang}';\n" for lang in langs)
    entries = ", ".join(identifier(lang) if identifier(lang) == lang else f"'{lang}': {identifier(lang)}"
                        for lang in langs)
    return (f"// {spec['about']} in each language besides English ({spec['english']}), one file each.\n"
            "// scripts/l10n/l10n.py merge writes this list from the files in this folder (docs/localization.md).\n"
            f"{imports}\nexport default {{ {entries} }};\n")


def add_region(root, lang):
    path = root / PROJECT
    text = path.read_text(encoding="utf-8")
    match = re.search(r"(knownRegions = \(\n)(.*?)(\n\t*\);)", text, re.S)
    lines = match.group(2).split("\n")
    indent = re.match(r"\s*", lines[0]).group(0)
    regions = [line.strip().rstrip(",").strip('"') for line in lines]
    if lang in regions:
        return False
    regions = ["Base"] + sorted([r for r in regions if r != "Base"] + [lang])
    spelled = [f'"{r}"' if not re.fullmatch(r"[A-Za-z0-9_]+", r) else r for r in regions]
    block = "\n".join(f"{indent}{r}," for r in spelled)
    path.write_text(text[:match.start(2)] + block + text[match.end(2):], encoding="utf-8")
    return True


def merge(root, lang):
    path = work_path(root, lang)
    errors, warnings = validate_file(root, path)
    if errors:
        for line in errors:
            print(line)
        raise SystemExit(f"{len(errors)} errors in {path.relative_to(root)}: nothing merged (validate --file)")
    answers = {item["id"]: item[lang] for item in json.loads(path.read_text(encoding="utf-8"))["strings"]
               if item["id"] and not empty(item.get(lang))}
    written = {}
    for where, name in catalogs(root).items():
        doc = json.loads((root / name).read_text(encoding="utf-8"))
        for key, item in doc.get("strings", {}).items():
            value = answers.get(entry_id(where, key))
            if value is not None and item.get("extractionState") != "stale":
                item.setdefault("localizations", {})[lang] = localization(value)
                written[where] = written.get(where, 0) + 1
        write_if_changed(root / name, catalog_dump(doc))
    for where, spec in TABLES.items():
        rows = english_table(where, (root / spec["source"]).read_text(encoding="utf-8"), spec["opening"])
        folder = root / spec["folder"]
        target = folder / f"{lang}.ts"
        table = translation_file(target) if target.exists() else {}
        for key, _, _ in rows:
            value = answers.get(entry_id(where, key))
            if value is not None:
                table[key] = to_table(value)
                written[where] = written.get(where, 0) + 1
        ordered = {key: table[key] for key, _, _ in rows if key in table}
        folder.mkdir(exist_ok=True)
        write_if_changed(target, table_text(where, lang, ordered))
        langs = sorted(p.stem for p in folder.glob("*.ts") if p.stem != "index")
        write_if_changed(folder / "index.ts", index_text(where, langs))
    added = add_region(root, lang)
    for where, count in written.items():
        print(f"{where}: {count} strings in {NAMES.get(lang, lang)}")
    print(f"{lang} {'added to' if added else 'already in'} knownRegions; {len(warnings)} warnings "
          "(validate --file … --warnings). Run `mise run loader` to rebuild the panel and the loader.")


# ---- main ---------------------------------------------------------------------------------------


USAGE = ("usage: l10n.py export <lang> [--missing] | todo <lang> [--count N] | fill <lang> <answers.json> |"
         " validate [--file <path>] [--warnings] | merge <lang>")


def main(argv):
    root = pathlib.Path(os.environ.get("WB_L10N_ROOT", ROOT))
    args = argv[1:]
    command = args[0] if args else ""
    try:
        if command == "export" and len(args) in (2, 3) and args[2:] in ([], ["--missing"]):
            export(root, args[1], args[2:] == ["--missing"])
        elif command == "todo" and len(args) in (2, 4) and (len(args) == 2 or args[2] == "--count"):
            todo(root, args[1], int(args[3]) if len(args) == 4 else 40)
        elif command == "fill" and len(args) == 3:
            return fill(root, args[1], args[2])
        elif command == "validate":
            show = "--warnings" in args
            rest = [a for a in args[1:] if a != "--warnings"]
            if rest[:1] == ["--file"] and len(rest) == 2:
                file = pathlib.Path(rest[1])
                return report(*validate_file(root, file if file.is_absolute() else root / file), show, rest[1])
            if rest:
                print(USAGE, file=sys.stderr)
                return 2
            return report(*validate_sources(root), show, f"strings in {', '.join(shipped(root))}")
        elif command == "merge" and len(args) == 2:
            merge(root, args[1])
        else:
            print(USAGE, file=sys.stderr)
            return 2
    except Unsupported as error:
        print(f"l10n: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
