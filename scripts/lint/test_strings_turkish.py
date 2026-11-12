"""Tests for strings-turkish.py: a string the app shows without Turkish must fail the lint, or a
Turkish TV shows it in English and nobody notices (five such strings piled up by 2026-11-12)."""

import importlib.util
import json
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("strings_turkish", pathlib.Path(__file__).with_name("strings-turkish.py"))
strings_turkish = importlib.util.module_from_spec(spec)
spec.loader.exec_module(strings_turkish)


def unit(value: str, state: str = "translated") -> dict:
    return {"stringUnit": {"state": state, "value": value}}


def check(strings: dict) -> list[str]:
    return strings_turkish.findings("Test.xcstrings", {"sourceLanguage": "en", "strings": strings})


class TurkishTests(unittest.TestCase):
    def test_a_translated_string_passes(self):
        self.assertEqual(check({"Bookmarks": {"localizations": {"tr": unit("Yer İmleri")}}}), [])

    def test_a_string_strings_sync_just_added_is_a_finding(self):
        # What xcstringstool sync writes for a new string: no localizations at all.
        found = check({"Couldn't save the setting": {}})
        self.assertEqual(len(found), 1)
        self.assertIn("Couldn't save the setting", found[0])
        self.assertIn("no Turkish", found[0])

    def test_english_alone_is_a_finding(self):
        entry = {"localizations": {"en": unit("%1$lld rules, %2$lld not supported here", "new")}}
        self.assertEqual(len(check({"%lld rules, %lld not supported here": entry})), 1)

    def test_an_empty_or_untranslated_value_is_a_finding(self):
        self.assertEqual(len(check({"A": {"localizations": {"tr": unit("")}}})), 1)
        self.assertEqual(len(check({"B": {"localizations": {"tr": unit("B", "needs_review")}}})), 1)

    def test_every_plural_case_needs_turkish(self):
        plural = {"one": unit("%lld sayfa"), "other": unit("", "new")}
        found = check({"%lld pages": {"localizations": {"tr": {"variations": {"plural": plural}}}}})
        self.assertEqual(len(found), 1)
        plural["other"] = unit("%lld sayfa")
        self.assertEqual(check({"%lld pages": {"localizations": {"tr": {"variations": {"plural": plural}}}}}), [])

    def test_stale_and_untranslatable_strings_are_skipped(self):
        # Stale: Xcode found it no longer in the code. shouldTranslate false: "%@" and the like.
        self.assertEqual(check({"Old": {"extractionState": "stale"}, "%@": {"shouldTranslate": False}}), [])

    def test_the_committed_catalogs_pass(self):
        root = strings_turkish.ROOT
        names = strings_turkish.catalogs(root)
        self.assertIn("Browser/Resources/Localizable.xcstrings", names)
        for name in names:
            self.assertEqual(strings_turkish.findings(name, json.loads((root / name).read_text(encoding="utf-8"))), [])


if __name__ == "__main__":
    unittest.main()
