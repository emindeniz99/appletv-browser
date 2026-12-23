"""Tests for concurrency-callbacks.py's int-of-double rule: a page's position of 1e300 seconds stopped
the app inside a log line (docs/bugs/2026-12-22-numbers-from-outside-stop-native-player.md), so the
lint must see an `Int(` in a string's interpolation too, and must leave the bounded forms alone."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "concurrency_callbacks", pathlib.Path(__file__).with_name("concurrency-callbacks.py"))
lint = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lint)


def rules(code: str, rel: str = "Browser/Video/Player.swift") -> list[str]:
    with tempfile.NamedTemporaryFile("w", suffix=".swift", delete=False) as handle:
        handle.write(code)
    return [rule for _, _, rule, _, _ in lint.findings_for(handle.name, rel)]


class IntOfDoubleTests(unittest.TestCase):
    # The native player's lines as they were on main before 2026-12-22.
    def test_the_players_lines_are_findings(self):
        for code in (
            'Diagnostics.log(.video, "Native player: playing on from \\(Int(start)) s \\(reason)")\n',
            '"SponsorBlock: skipped from \\(Int(time)) s to \\(Int(skip.to.rounded())) s"\n',
            "details.width = Int(largest.width.rounded())\n",
            "let sizes = widths.map { Int($0) }\n",
        ):
            with self.subTest(code=code):
                self.assertEqual(rules(code), ["int-of-double"])

    def test_bounded_and_text_forms_pass(self):
        for code in (
            '"playing on from \\(Int(saturating: start)) s"\n',
            "let whole = Int(exactly: value)\n",
            "let number = Int(String(scalar))\n",
            "let parts = text.split(separator: \"/\").compactMap { Int($0) }\n",
            "let entry = UInt(value) + CGInt(value)\n",
            "// Int(start) in a comment\n",
        ):
            with self.subTest(code=code):
                self.assertEqual(rules(code), [])

    def test_the_package_is_asked_only_about_rounded_numbers(self):
        package = "Packages/BrowserCore/Sources/BrowserCore/File.swift"
        self.assertEqual(rules("let size = Int(le32(bytes, cursor))\n", package), [])
        self.assertEqual(rules("let s = Int(position.rounded(.down))\n", package), ["int-of-double"])


if __name__ == "__main__":
    unittest.main()
