"""Tests for editable-fields.py: a script that takes only contenteditable="true" for editable misses
the bare attribute and plaintext-only, and the remote then cannot fill those elements
(docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md), so the lint must find each spelling
the app had."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("editable_fields", pathlib.Path(__file__).with_name("editable-fields.py"))
editable_fields = importlib.util.module_from_spec(spec)
spec.loader.exec_module(editable_fields)


def checkout(code: str, path: str = "Browser/Browser/PageScripts.swift") -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    file = root / path
    file.parent.mkdir(parents=True)
    file.write_text(code)
    return root


class EditableFieldsTests(unittest.TestCase):
    def test_the_spellings_the_app_had_are_found(self):
        for code, path in (
            ("var field = e.closest ? e.closest('input,textarea,select,[contenteditable=true]') : null;\n",
             "Browser/Browser/PageScripts.swift"),
            ('    "a[href],button,[contenteditable=true],"\n', "Packages/BrowserCore/Sources/BrowserCore/PageLinks.swift"),
            ("if (tag === 'SELECT' || attr(el, 'contenteditable') === 'true') { return 'f'; }\n",
             "Packages/BrowserCore/Sources/BrowserCore/PageLinks.swift"),
            ('let selector = "[contenteditable=\\"true\\"]"\n', "Browser/Browser/PageScripts.swift"),
            # The widened selector before the false exclusion: it took an island marked false.
            ('    + "[onclick],[tabindex],[contenteditable]"\n', "Packages/BrowserCore/Sources/BrowserCore/ClickCatchers.swift"),
            ('    "a[href],[contenteditable]:not([contenteditable=true]),"\n', "Browser/Browser/PageScripts.swift"),
        ):
            with self.subTest(code=code):
                found = editable_fields.findings(checkout(code, path))
                self.assertEqual(len(found), 1, found)

    def test_the_ways_that_find_every_editable_element_pass(self):
        for code in (
            "var editable = e.isContentEditable;\n",
            '    public static let editableSelector = "[contenteditable]:not([contenteditable=false i])"\n',
            '    "a[href],[contenteditable]:not([contenteditable=\\"false\\" i]),"\n',
            "// [contenteditable=true] matched only the first.\n",
        ):
            with self.subTest(code=code):
                self.assertEqual(editable_fields.findings(checkout(code)), [])


if __name__ == "__main__":
    unittest.main()
