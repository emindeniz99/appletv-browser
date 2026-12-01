"""Tests for apple_terms.py: a term is matched through the key both languages share, since Apple's
interface files key their strings by object ID ("955-fs-qm4.title"), not by the English text, and
Apple's folder for a language may not be the catalog's code (pt_BR for pt-BR)."""

import importlib.util
import pathlib
import plistlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("apple_terms", pathlib.Path(__file__).with_name("apple_terms.py"))
apple_terms = importlib.util.module_from_spec(spec)
spec.loader.exec_module(apple_terms)


class PairsTests(unittest.TestCase):
    def test_strings_pair_through_their_key_and_apples_folder_name(self):
        with tempfile.TemporaryDirectory() as folder:
            root = pathlib.Path(folder) / "Safari.framework"
            for name, value in (("en", "Find on Page"), ("pt_BR", "Buscar na Página"), ("de", "Auf Seite suchen")):
                (root / f"{name}.lproj").mkdir(parents=True)
                with open(root / f"{name}.lproj" / "Menu.strings", "wb") as f:
                    plistlib.dump({"x1-ab.title": value}, f, fmt=plistlib.FMT_BINARY)
            self.assertEqual(list(apple_terms.pairs(root, "pt-BR")),
                             [("Find on Page", "Buscar na Página", "Safari.framework")])

    def test_brazilian_portuguese_is_macos_pt_folder_never_the_european_one(self):
        # macOS has pt.lproj (Brazilian) beside pt_PT.lproj (European): with pt_BR alone, every
        # Brazilian lookup on the Mac came back empty.
        with tempfile.TemporaryDirectory() as folder:
            root = pathlib.Path(folder) / "Safari.framework"
            for name, value in (("en", "Bookmarks"), ("pt", "Favoritos"), ("pt_PT", "Marcadores")):
                (root / f"{name}.lproj").mkdir(parents=True)
                with open(root / f"{name}.lproj" / "Menu.strings", "wb") as f:
                    plistlib.dump({"k": value}, f, fmt=plistlib.FMT_BINARY)
            self.assertEqual(list(apple_terms.pairs(root, "pt-BR")), [("Bookmarks", "Favoritos", "Safari.framework")])

    def test_loctables_hold_every_language_in_one_file(self):
        with tempfile.TemporaryDirectory() as folder:
            root = pathlib.Path(folder) / "TVSettings.app"
            root.mkdir()
            with open(root / "Localizable.loctable", "wb") as f:
                plistlib.dump({"en": {"K": "Top Shelf"}, "de": {"K": "Top Shelf"}}, f, fmt=plistlib.FMT_BINARY)
            self.assertEqual(list(apple_terms.pairs(root, "de")), [("Top Shelf", "Top Shelf", "TVSettings.app")])


if __name__ == "__main__":
    unittest.main()
