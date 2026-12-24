"""Tests for l10n.py. Each failing fixture is a way a language has shipped wrong somewhere: a string
with no translation (five piled up in Turkish by 2026-11-12, scripts/lint history), a format
argument of the wrong type (a crash, or another argument's text), a Siri phrase without
${applicationName} (Siri drops the phrase), a Russian plural without "few" (21-24 read the "other"
form). The round trip at the end is what a translator and the coordinator run: export, fill,
merge, validate, with merge writing only additions and the same bytes the second time."""

import contextlib
import ctypes
import importlib.util
import io
import json
import pathlib
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("l10n", pathlib.Path(__file__).with_name("l10n.py"))
l10n = importlib.util.module_from_spec(spec)
spec.loader.exec_module(l10n)


def unit(value, state="translated"):
    return {"stringUnit": {"state": state, "value": value}}


def plural(lang_cases, state="translated"):
    return {"variations": {"plural": {case: unit(text, state) for case, text in lang_cases.items()}}}


def errors(english, value, lang="de", turkish=None):
    return l10n.findings(english, turkish, value, lang)[0]


def warnings(english, value, lang="de", turkish=None):
    return l10n.findings(english, turkish, value, lang)[1]


class TextTests(unittest.TestCase):
    def test_a_plain_translation_passes(self):
        self.assertEqual(l10n.findings("Bookmarks", "Yer İmleri", "Lesezeichen", "de"), ([], []))

    def test_a_missing_or_empty_translation_is_an_error(self):
        self.assertEqual(errors("Bookmarks", None), ["is missing"])
        self.assertEqual(errors("Bookmarks", "  "), ["is empty"])

    def test_a_format_argument_of_another_type_is_an_error(self):
        # %@ where English has %lld reads an integer as an object pointer: a crash.
        self.assertTrue(errors("%lld pages", "%@ Seiten"))

    def test_a_dropped_or_extra_argument_is_an_error(self):
        self.assertTrue(errors("%@ blocked", "Blockiert"))
        self.assertTrue(errors("%@ blocked", "%@ von %@ blockiert"))

    def test_reordering_needs_numbered_arguments(self):
        english = "%lld pages on %@"
        # Plain specifiers in another order hand the integer to %@.
        self.assertTrue(errors(english, "Auf %@: %lld Seiten"))
        self.assertEqual(errors(english, "Auf %2$@: %1$lld Seiten"), [])
        self.assertEqual(errors(english, "%lld Seiten auf %@"), [])

    def test_mixing_numbered_and_plain_specifiers_is_an_error(self):
        self.assertTrue(errors("%@ and %@", "%2$@ und %@"))

    def test_english_with_numbered_arguments_accepts_plain_ones_in_order(self):
        # Xcode writes "%1$@ … %2$@" for English when a key has several %@.
        self.assertEqual(errors("%1$@\n%2$@", "%@\n%@"), [])

    def test_a_literal_percent_must_stay_escaped_in_a_format(self):
        self.assertEqual(errors("Zoom %lld%%", "Zoom %lld %%"), [])
        self.assertTrue(errors("Zoom %lld%%", "Zoom %lld"))

    def test_text_without_arguments_is_not_read_as_a_format(self):
        # "100 % zu" would parse as %zu; the string has no arguments, so it is never formatted.
        self.assertEqual(errors("Goes back to 100%", "Setzt auf 100 % zurück"), [])

    def test_siri_and_panel_placeholders_must_stay(self):
        self.assertTrue(errors("Go home in ${applicationName}", "Nach Hause in ${App-Name}"))
        self.assertTrue(errors("Go home in ${applicationName}", "Nach Hause"))
        self.assertEqual(errors("Go home in ${applicationName}", "In ${applicationName} zur Startseite"), [])
        self.assertTrue(errors("Version {0}", "Version"))
        self.assertEqual(errors("Version {0}", "Version {0}"), [])

    def test_the_english_text_where_turkish_has_its_own_is_a_warning(self):
        self.assertEqual(warnings("Bookmarks", "Bookmarks", turkish="Yer İmleri"),
                         ["is the English text, where Turkish has its own"])
        # Turkish kept the English word too: a name, not a leftover.
        self.assertEqual(warnings("Wikipedia", "Wikipedia", turkish="Wikipedia"), [])
        # Turkish itself is never warned about English it shares.
        self.assertEqual(warnings("Bookmarks", "Bookmarks", lang="tr", turkish="Bookmarks"), [])

    def test_a_value_of_specifiers_alone_is_not_english_left_over(self):
        # "%lld%%" has no word to translate: it is the same in every language.
        self.assertEqual(warnings("%lld%%", "%lld%%", turkish="%%%lld"), [])


class WidthTests(unittest.TestCase):
    """The width check: a label in a fixed width is measured as tvOS draws it. The German pilot's
    "Werbung auf dieser Website blockieren" was cut in the page menu; "Werbung hier blockieren" fits."""

    @staticmethod
    def check(key, value, lang="de"):
        entry = {"where": "Localizable", "key": key, "values": {"en": key, lang: value}}
        return l10n.width_findings([(entry, lang, value)])

    def test_a_label_wider_than_its_place_fails(self):
        found = self.check("Block Ads on This Site", "Werbung auf dieser Website blockieren")
        self.assertEqual(len(found), 1)
        self.assertIn("page menu row holds 500", found[0])

    def test_a_label_that_fits_passes(self):
        self.assertEqual(self.check("Block Ads on This Site", "Werbung hier blockieren"), [])

    def test_wide_characters_are_measured_as_drawn(self):
        # Twenty Japanese characters are about 580 pt at 29 pt: no longer a row's 500.
        self.assertTrue(self.check("Find on Page", "ページ" * 7))
        self.assertEqual(self.check("Find on Page", "ページを検索"), [])

    def test_a_label_outside_the_table_is_not_measured(self):
        self.assertEqual(self.check("Bookmarks", "Lesezeichen" * 20), [])


class PluralTests(unittest.TestCase):
    english = {"plural": {"one": "%lld page", "other": "%lld pages"}}

    def test_each_language_has_exactly_its_cldr_cases(self):
        self.assertEqual(errors(self.english, {"plural": {"one": "%lld Seite", "other": "%lld Seiten"}}), [])
        russian = {"one": "%lld страница", "few": "%lld страницы", "other": "%lld страниц"}
        found = errors(self.english, {"plural": russian}, lang="ru")
        self.assertEqual(len(found), 1)
        self.assertIn("many", found[0])
        russian["many"] = "%lld страниц"
        self.assertEqual(errors(self.english, {"plural": russian}, lang="ru"), [])
        # Japanese has one form: an extra "one" is never chosen and hides a mistake.
        self.assertTrue(errors(self.english, {"plural": {"one": "%lldページ", "other": "%lldページ"}}, lang="ja"))
        self.assertEqual(errors(self.english, {"plural": {"other": "%lldページ"}}, lang="ja"), [])

    def test_every_case_keeps_the_arguments(self):
        found = errors(self.english, {"plural": {"one": "Eine Seite", "other": "%lld Seiten"}})
        self.assertEqual(len(found), 1)
        self.assertIn("(one)", found[0])

    def test_a_language_without_a_known_rule_fails_loudly(self):
        self.assertTrue(errors(self.english, {"plural": {"other": "%lld"}}, lang="xx"))

    def test_a_single_form_language_may_drop_the_variation(self):
        self.assertEqual(errors(self.english, "%lldページ", lang="ja"), [])
        self.assertTrue(errors(self.english, "%lld Seiten", lang="de"))

    def test_the_rules_are_the_systems(self):
        # ICU decides which case Foundation picks at run time; the table must say the same.
        icu = ctypes.CDLL("/usr/lib/libicucore.dylib")
        icu.uplrules_open.restype = icu.uplrules_getKeywords.restype = ctypes.c_void_p
        icu.uplrules_open.argtypes = [ctypes.c_char_p, ctypes.POINTER(ctypes.c_int)]
        icu.uplrules_getKeywords.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
        icu.uenum_next.restype = ctypes.c_char_p
        icu.uenum_next.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int)]
        for lang, expected in l10n.PLURALS.items():
            status = ctypes.c_int(0)
            rules = icu.uplrules_open(lang.replace("-", "_").encode(), ctypes.byref(status))
            keywords = icu.uplrules_getKeywords(rules, ctypes.byref(status))
            found = set()
            while (word := icu.uenum_next(keywords, None, ctypes.byref(status))) is not None:
                found.add(word.decode())
            self.assertEqual(found, expected, lang)


class TableTests(unittest.TestCase):
    def test_english_tables_are_read_with_their_section_comments(self):
        text = ("const en = {\n  // Connection\n  // and status\n  connecting: 'Connecting…',\n"
                "  'diag-cleared': \"The TV's log\",\n  // Other\n  a: 'x\\'s',\n};\n")
        rows = l10n.english_table("PhonePanel", text, "const en = {")
        self.assertEqual(rows, [("connecting", "Connecting…", "Connection and status"),
                                ("diag-cleared", "The TV's log", "Connection and status"), ("a", "x's", "Other")])

    def test_a_value_that_is_not_one_literal_fails_loudly(self):
        with self.assertRaises(l10n.Unsupported):
            l10n.english_table("PhonePanel", "const en = {\n  a: 'x' + y,\n};\n", "const en = {")

    def test_a_count_in_the_panel_is_read_with_its_forms(self):
        # "{0} bookmarks will be deleted" put "1" into one form and read "1 bookmarks"; Russian needs
        # a form for 2 to 4 and one for 5 on, which only the count's own forms can give.
        text = "const en = {\n  deleted: { one: '{0} page will leave.', other: '{0} pages will leave.' },\n};\n"
        rows = l10n.english_table("PhonePanel", text, "const en = {")
        self.assertEqual(rows, [("deleted", {"plural": {"one": "{0} page will leave.", "other": "{0} pages will leave."}},
                                 None)])

    def test_an_english_count_without_one_and_other_fails_loudly(self):
        with self.assertRaises(l10n.Unsupported):
            l10n.english_table("PhonePanel", "const en = {\n  a: { other: '{0} pages' },\n};\n", "const en = {")

    def test_language_file_names_become_identifiers(self):
        self.assertEqual(l10n.identifier("zh-Hans"), "zhHans")
        self.assertIn("'pt-BR': ptBR", l10n.index_text("PhonePanel", ["de", "pt-BR"]))



def entry(where, key, **values):
    return {"where": where, "key": key, "values": values, "done": {lang: True for lang in values}}


class SettingsPathTests(unittest.TestCase):
    """The phone's "Not paired" page sent people to "the menu, choose Phone Remote" for months after
    the TV's menu was gone (docs/bugs/2026-12-16-unpaired-page-names-a-removed-menu.md): text on the
    phone names TV places that only the app's code can confirm, so the lint checks each one."""

    PAGES = {"General", "Phone Remote", "About"}
    LABELS = [entry("Localizable", "Phone Remote", en="Phone Remote", de="Telefon-Fernbedienung"),
              entry("Localizable", "Pair a Phone", en="Pair a Phone", de="Telefon koppeln"),
              entry("Localizable", "About", en="About", de="Info"),
              entry("Localizable", "General", en="General", de="Allgemein"),
              entry("Localizable", "Userscripts", en="Userscripts", de="Userscripts"),
              entry("Localizable", "Extensions", en="Extensions", de="Erweiterungen")]

    def findings(self, *tables):
        return l10n.settings_path_findings(self.LABELS + list(tables), self.PAGES)

    def test_a_real_path_and_its_translation_pass(self):
        text = entry("Loader", "unpairedText", en="On the TV, open Settings > Phone Remote > Pair a Phone.",
                     de="Öffne auf dem Apple TV Einstellungen > Telefon-Fernbedienung > Telefon koppeln.")
        self.assertEqual(self.findings(text), [])

    def test_a_path_ends_at_the_words_after_its_last_name(self):
        text = entry("PhonePanel", "diagClearText", en="Settings > About on the TV has the same button.",
                     de="Einstellungen > Info auf dem Apple TV hat dieselbe Taste.")
        self.assertEqual(self.findings(text), [])

    def test_the_removed_menu_is_an_error(self):
        # The text the loader shipped from its first version until 2026-12-17.
        text = entry("Loader", "unpairedText",
                     en="On the TV, open the menu, choose Phone Remote, and scan the code with your phone's camera.")
        self.assertEqual(len(self.findings(text)), 1)
        self.assertIn("the TV's menu", self.findings(text)[0])

    def test_the_panels_old_name_is_an_error(self):
        # Four texts of 0.9.0 sent people to "This Site", a panel called Website Settings by then
        # (docs/bugs/2026-12-23-text-names-this-site-now-website-settings.md).
        for old in ["This Site can choose differently for one site.", "Choose them in This Site.",
                    "This Site > Hide an Element hides one for good.", "This Site choices"]:
            found = self.findings(entry("PhonePanel", "x", en=old))
            self.assertEqual(len(found), 1, old)
            self.assertIn("Website Settings", found[0])
        for button in ["Reset This Site", "Block Ads on This Site", "This Site"]:
            self.assertEqual(self.findings(entry("Localizable", button, en=button)), [])

    def test_a_path_from_website_settings_names_rows(self):
        labels = [entry("Localizable", "Website Settings", en="Website Settings", de="Website-Einstellungen"),
                  entry("Localizable", "Hide an Element", en="Hide an Element", de="Element ausblenden")]
        good = entry("Localizable", "x", en="Website Settings > Hide an Element hides one for good.",
                     de="„Website-Einstellungen“ > „Element ausblenden“ blendet eines dauerhaft aus.")
        self.assertEqual(self.findings(*labels, good), [])
        stale = entry("Localizable", "x", en="Website Settings > Hide an Element hides one for good.",
                      de="„Diese Website“ > „Element ausblenden“ blendet eines dauerhaft aus.")
        self.assertIn("Website-Einstellungen", self.findings(*labels, stale)[0])
        self.assertIn("names no row", self.findings(
            *labels, entry("Localizable", "x", en="Website Settings > Pick an Element."))[0])

    def test_a_row_named_as_a_page_is_an_error(self):
        # Userscripts is a row of General, not a page of Settings.
        text = entry("PhonePanel", "x", en="See Settings > Userscripts.")
        self.assertIn("not one of the pages", self.findings(text)[0])

    def test_a_row_the_app_does_not_show_is_an_error(self):
        text = entry("PhonePanel", "x", en="Settings > Phone Remote > Pair This Phone.")
        self.assertIn("names no row", self.findings(text)[0])

    def test_a_translation_without_the_paths_names_is_an_error(self):
        # The German text as it was: the old menu, with the page's name but not the row's.
        text = entry("Loader", "unpairedText", en="On the TV, open Settings > Phone Remote > Pair a Phone.",
                     de="Öffne auf dem Apple TV das Menü, wähle „Telefon-Fernbedienung“.")
        found = self.findings(text)
        self.assertEqual(len(found), 1)
        self.assertIn("[de]", found[0])
        self.assertIn("Telefon koppeln", found[0])

    def test_the_word_settings_may_be_inflected(self):
        # Russian puts Settings in the prepositional case ("в Настройках"); only the names after it are
        # the app's labels as they stand.
        labels = [entry("Localizable", "Phone Remote", en="Phone Remote", ru="Пульт на телефоне")]
        text = entry("PhonePanel", "nameHelp", en="The TV lists phones in Settings > Phone Remote.",
                     ru="Apple TV показывает телефоны в Настройках > Пульт на телефоне.")
        self.assertEqual(l10n.settings_path_findings(labels + [text], self.PAGES), [])

    def test_the_app_strings_are_checked(self):
        # The TV's toast sent people to "Settings > Userscripts" after Userscripts moved into General
        # (docs/bugs/2026-12-17-tv-text-names-moved-settings-pages.md).
        text = entry("Localizable", "Userscript updates: %lld. See Settings > Userscripts.",
                     en="Userscript updates: %lld. See Settings > Userscripts.")
        self.assertIn("not one of the pages", self.findings(text)[0])

    def test_an_app_string_translation_without_the_paths_names_is_an_error(self):
        text = entry("Localizable", ", in Settings > General > Extensions",
                     en=", in Settings > General > Extensions", de=", unter Einstellungen > Erweiterungen")
        found = self.findings(text)
        self.assertEqual(len(found), 1)
        self.assertIn("Allgemein", found[0])

    def test_tvos_own_settings_are_not_checked(self):
        # The app's text names tvOS's Settings app too, whose pages the app does not draw.
        text = entry("Localizable", "x", en="Choose one in the Apple TV's Settings > Accessibility > Voice.")
        self.assertEqual(self.findings(text), [])

    def test_a_name_the_app_fills_in_ends_a_path(self):
        text = entry("Localizable", "x", en="%1$@ asks for more access. Turn it on in Settings > General > "
                     "Extensions > %2$@.", de="%1$@ möchte mehr Zugriff. Schalte ihn unter Einstellungen > "
                     "Allgemein > Erweiterungen > %2$@ ein.")
        self.assertEqual(self.findings(text), [])

    def test_the_settings_pages_are_read_from_the_app(self):
        pages = l10n.settings_pages(l10n.ROOT)
        self.assertIn("Phone Remote", pages)
        self.assertIn("General", pages)
        self.assertNotIn("Userscripts", pages)


ENGLISH_PANEL = ("const en = {\n  // Status\n  connecting: 'Connecting…',\n  version: 'Version {0}',\n"
                 "  lines: { one: '{0} line', other: '{0} lines' },\n};\n")
ENGLISH_LOADER = "const EN = {\n  approve: 'Check that the TV shows %s.',\n};\n"
PROJECT = "\t\t\tknownRegions = (\n\t\t\t\tBase,\n\t\t\t\ten,\n\t\t\t\ttr,\n\t\t\t);\n"


def page_words(lang, skip_ad, dot):
    return json.dumps({"language": lang, "skipAd": skip_ad, "spokenDot": dot,
                       "sources": {"skipAd": "a player's strings", "spokenDot": "none: no source"}})


class RepositoryTests(unittest.TestCase):
    """A small repository with every place a string lives, in English and Turkish."""

    def setUp(self):
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))
        self.folder = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.folder.name)
        catalog = {"sourceLanguage": "en", "version": "1.0", "strings": {
            "Bookmarks": {"localizations": {"tr": unit("Yer İmleri")}},
            "%lld pages on %@": {"comment": "A site's pages", "localizations": {
                "en": plural({"one": "%lld page on %@", "other": "%lld pages on %@"}),
                "tr": plural({"one": "%2$@ sitesinde %1$lld sayfa", "other": "%2$@ sitesinde %1$lld sayfa"})}},
            "Old": {"extractionState": "stale"},
            " · ": {"shouldTranslate": False},
        }}
        self.write("Browser/Resources/Localizable.xcstrings", l10n.catalog_dump(catalog))
        self.write(l10n.PROJECT, PROJECT)
        self.write(l10n.TABLES["PhonePanel"]["source"], ENGLISH_PANEL)
        self.write(l10n.TABLES["Loader"]["source"], ENGLISH_LOADER)
        self.write(l10n.TABLES["PhonePanel"]["folder"] + "/tr.ts",
                   l10n.table_text("PhonePanel", "tr", {"connecting": "Bağlanıyor…", "version": "Sürüm {0}",
                                                         "lines": {"one": "{0} satır", "other": "{0} satır"}}))
        self.write(l10n.TABLES["Loader"]["folder"] + "/tr.ts",
                   l10n.table_text("Loader", "tr", {"approve": "TV’nin %s gösterdiğini kontrol edin."}))
        self.write(f"{l10n.PAGE_WORDS}/en.json", page_words("en", ["Skip Ad"], ["dot"]))
        self.write(f"{l10n.PAGE_WORDS}/tr.json", page_words("tr", ["Reklamı Atla"], []))
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "add", "."], check=True)

    def tearDown(self):
        self.folder.cleanup()

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def read(self, name):
        return (self.root / name).read_text(encoding="utf-8")

    def answers(self, lang, values):
        work = json.loads(self.read(f"l10n/{lang}.json"))
        by_key = {(item["where"], item["key"]): item["id"] for item in work["strings"]}
        path = self.root / "answers.json"
        path.write_text(json.dumps({by_key[k]: v for k, v in values.items()}), encoding="utf-8")
        return path

    def test_the_turkish_repository_passes(self):
        self.assertEqual(l10n.validate_sources(self.root), ([], []))

    def test_a_string_strings_sync_just_added_fails_for_every_shipped_language(self):
        # What xcstringstool sync writes for a new string: no localizations at all.
        doc = json.loads(self.read("Browser/Resources/Localizable.xcstrings"))
        doc["strings"]["Couldn't save the setting"] = {}
        self.write("Browser/Resources/Localizable.xcstrings", l10n.catalog_dump(doc))
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(found, ["Localizable: \"Couldn't save the setting\" has no Turkish"])

    def test_a_choice_that_claims_to_be_the_default_is_an_error(self):
        # Why: the label is a fixed word, the default lives in BrowserSettings; they drifted apart once.
        doc = json.loads(self.read("Browser/Resources/Localizable.xcstrings"))
        doc["strings"]["Apple TV (default)"] = {"localizations": {"tr": unit("Apple TV (varsayılan)")}}
        self.write("Browser/Resources/Localizable.xcstrings", l10n.catalog_dump(doc))
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn('says "(default)"', found[0])

    def test_a_value_not_marked_translated_is_an_error(self):
        doc = json.loads(self.read("Browser/Resources/Localizable.xcstrings"))
        doc["strings"]["Bookmarks"]["localizations"]["tr"] = unit("Yer İmleri", "needs_review")
        self.write("Browser/Resources/Localizable.xcstrings", l10n.catalog_dump(doc))
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("not marked translated", found[0])

    def test_a_language_outside_knownregions_is_an_error(self):
        doc = json.loads(self.read("Browser/Resources/Localizable.xcstrings"))
        doc["strings"]["Bookmarks"]["localizations"]["de"] = unit("Lesezeichen")
        self.write("Browser/Resources/Localizable.xcstrings", l10n.catalog_dump(doc))
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("knownRegions", found[0])

    def test_a_shipped_language_without_its_panel_file_is_one_error(self):
        (self.root / l10n.TABLES["Loader"]["folder"] / "tr.ts").unlink()
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(found, [f"Loader has no Turkish: {l10n.TABLES['Loader']['folder']}/tr.ts (merge writes it)"])

    def test_a_shipped_language_needs_its_words_matched_on_pages(self):
        # Without tr.json a Turkish site's "Reklamı Atla" would stop being found, with no error anywhere.
        (self.root / l10n.PAGE_WORDS / "tr.json").unlink()
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("has no Turkish: write tr.json", found[0])

    def test_every_list_of_english_needs_a_source_or_a_reason(self):
        words = json.loads(self.read(f"{l10n.PAGE_WORDS}/tr.json"))
        del words["spokenDot"]
        words["sources"]["skipAd"] = ""
        self.write(f"{l10n.PAGE_WORDS}/tr.json", json.dumps(words))
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(sorted(found), [f"{l10n.PAGE_WORDS}/tr.json gives no source for skipAd (or, for an empty list, why)",
                                         f"{l10n.PAGE_WORDS}/tr.json has no list spokenDot of words ([] when none is confirmed)"])

    def test_words_for_a_language_that_is_not_shipped_are_an_error(self):
        self.write(f"{l10n.PAGE_WORDS}/de.json", page_words("de", ["Werbung überspringen"], ["Punkt"]))
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(found, [f"{l10n.PAGE_WORDS}/de.json is for de, which is not in knownRegions"])

    def test_export_fill_merge_round_trip(self):
        before = self.read("Browser/Resources/Localizable.xcstrings")
        l10n.export(self.root, "de", missing_only=False)
        work = json.loads(self.read("l10n/de.json"))
        self.assertEqual(len(work["strings"]), 6)
        pages = next(item for item in work["strings"] if item["key"] == "%lld pages on %@")
        # The translator sees English and Turkish side by side, and the cases German needs.
        self.assertEqual(pages["comment"], "A site's pages")
        self.assertIn("tr", pages)
        self.assertEqual(pages["de"], {"plural": {"one": "", "other": ""}})
        self.assertEqual(l10n.fill(self.root, "de", self.answers("de", {
            ("Localizable", "Bookmarks"): "Lesezeichen",
            ("Localizable", "%lld pages on %@"): {"plural": {"one": "%lld Seite auf %@", "other": "%lld Seiten auf %@"}},
            ("PhonePanel", "connecting"): "Verbinde …",
            ("PhonePanel", "version"): "Version {0}",
            ("PhonePanel", "lines"): {"plural": {"one": "{0} Zeile", "other": "{0} Zeilen"}},
        })), 0)
        # One string left: merge refuses a file with errors and changes nothing.
        with self.assertRaises(SystemExit):
            l10n.merge(self.root, "de")
        self.assertEqual(self.read("Browser/Resources/Localizable.xcstrings"), before)
        l10n.fill(self.root, "de", self.answers("de", {("Loader", "approve"): "Prüfe, ob der TV %s zeigt."}))
        # A re-export keeps the answers.
        l10n.export(self.root, "de", missing_only=False)
        kept = {item["key"]: item["de"] for item in json.loads(self.read("l10n/de.json"))["strings"]}
        self.assertEqual(kept["Bookmarks"], "Lesezeichen")
        l10n.merge(self.root, "de")
        after = self.read("Browser/Resources/Localizable.xcstrings")
        # Only additions: every old line is still there, in order.
        old, new = before.splitlines(), iter(after.splitlines())
        self.assertTrue(all(line in new for line in old), "merge changed or moved existing lines")
        self.assertIn("\t\t\t\tde,\n", self.read(l10n.PROJECT))
        # Merging ships the language, which then needs its words matched on pages, written by hand.
        self.assertIn(f"{l10n.PAGE_WORDS}/ has no German", l10n.validate_sources(self.root)[0][0])
        self.write(f"{l10n.PAGE_WORDS}/de.json", page_words("de", ["Werbung überspringen"], ["Punkt"]))
        # "Version {0}" is the same word in German: a warning to look at, never an error.
        self.assertEqual(l10n.validate_sources(self.root),
                         ([], ['PhonePanel: "version" [de] is the English text, where Turkish has its own']))
        # The panel's table holds a count's forms as the panel reads them: {"one": …, "other": …}.
        german = l10n.translation_file(self.root / l10n.TABLES["PhonePanel"]["folder"] / "de.ts")
        self.assertEqual(german["lines"], {"one": "{0} Zeile", "other": "{0} Zeilen"})
        index = self.read(l10n.TABLES["PhonePanel"]["folder"] + "/index.ts")
        self.assertIn("export default { de, tr };", index)
        # A second merge changes nothing.
        snapshot = {p: p.read_bytes() for p in self.root.rglob("*") if p.is_file() and ".git" not in p.parts}
        l10n.merge(self.root, "de")
        self.assertEqual(snapshot, {p: p.read_bytes() for p in snapshot})

    def test_a_shipped_language_the_readme_does_not_name_twice_is_an_error(self):
        # Shipping a language adds it to the README's first paragraph and its Strings section; a
        # rewrap that splits "Portuguese (Brazil)" over two lines must not hide it.
        self.write("README.md", "In English and Turkish.\n\n## Strings\n\nEnglish and\nTurkish.\n")
        self.assertEqual(l10n.validate_sources(self.root), ([], []))
        self.write("README.md", "In English and Turkish.\n\n## Strings\n\nEnglish only.\n")
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("README.md does not name Turkish in both", found[0])

    def test_a_count_formatted_before_the_catalog_sees_it_is_an_error(self):
        # "\(rules.formatted()) rules" is the key "%@ rules": the catalog gets text, not a number,
        # so it cannot pick "1 Regel" or "5 правил". The number itself (%lld) gets its plural form,
        # and String(localized:) still groups its digits by the locale.
        self.write("Browser/UI/Lists.swift", 'let a = String(localized: "\\(rules.formatted()) rules")\n'
                   'let b = Text("\\(name) has \\((list.rules ?? 0).formatted()) rules")\n')
        found, _ = l10n.validate_sources(self.root)
        self.assertEqual([f.split(" ", 1)[0] for f in found], ["Browser/UI/Lists.swift:1", "Browser/UI/Lists.swift:2"])
        self.assertIn("plural", found[0])
        # The number itself, a date with its style, and a number formatted outside a localized
        # string are fine.
        self.write("Browser/UI/Lists.swift", 'let a = String(localized: "\\(rules) rules")\n'
                   'let b = String(localized: "updated \\(date.formatted(date: .abbreviated, time: .omitted))")\n'
                   'let c = rules.formatted()\n')
        self.assertEqual(l10n.validate_sources(self.root), ([], []))

    def test_missing_only_exports_what_a_language_still_lacks(self):
        l10n.export(self.root, "tr", missing_only=True)
        self.assertEqual(json.loads(self.read("l10n/tr.json"))["strings"], [])

    def test_a_region_with_a_script_or_region_is_quoted_as_xcode_writes_it(self):
        l10n.add_region(self.root, "zh-Hans")
        self.assertIn('\t\t\t\t"zh-Hans",\n', self.read(l10n.PROJECT))
        self.assertFalse(l10n.add_region(self.root, "zh-Hans"))


class CommittedTests(unittest.TestCase):
    def test_the_committed_strings_pass(self):
        errors_, _ = l10n.validate_sources(l10n.ROOT)
        self.assertEqual(errors_, [])
        self.assertIn("Localizable", l10n.catalogs(l10n.ROOT))


if __name__ == "__main__":
    unittest.main()
