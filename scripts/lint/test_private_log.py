"""Tests for private-log.py: a diagnostics line that can name a site must ask whether the tab is
private, or say why no private tab gets there
(docs/bugs/2026-12-23-log-names-a-private-tabs-video.md)."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("private_log", pathlib.Path(__file__).with_name("private-log.py"))
private_log = importlib.util.module_from_spec(spec)
spec.loader.exec_module(private_log)


def findings(code: str, name: str = "Player.swift", allow: str = "") -> list[str]:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "Browser").mkdir()
    (root / "Browser" / name).write_text(code)
    path = root / "private-log.allow"
    path.write_text(allow)
    return private_log.findings(root, path)


class PrivateLogTests(unittest.TestCase):
    # As they were on main before the fix: each told what a private tab played, opened or ran.
    def test_the_lines_of_the_bug_are_findings(self):
        for code, name in (
            ('Diagnostics.log(\n    .video,\n    "SponsorBlock: skipped from \\(Int(time)) s"\n)\n', "Player.swift"),
            ('Diagnostics.log(.navigation, "A page asked for the YouTube app without a click")\n', "BrowserTab.swift"),
            ('Diagnostics.log(.navigation, "Opening the \\(url.scheme ?? "") app")\n', "AppOpener.swift"),
            ('Diagnostics.log(.video, "failed: \\(nsError.localizedDescription)")\n', "Player.swift"),
            ('Diagnostics.log(.engine, "Userscript \\(record.name) called \\(name)")\n', "UserscriptHost.swift"),
        ):
            with self.subTest(code=code):
                self.assertEqual(len(findings(code, name)), 1)

    def test_a_line_that_asks_passes(self):
        for code in (
            'Diagnostics.log(.video, isPrivate: isPrivate, "SponsorBlock: undone")\n',
            'if !isPrivate {\n    Diagnostics.log(.navigation, "Reader on \\(url?.host() ?? "")")\n}\n',
            'Diagnostics.log(.video, "Native player: stalled at \\(Int(time)) s")\n',
        ):
            with self.subTest(code=code):
                self.assertEqual(findings(code), [])

    def test_a_question_far_above_does_not_count(self):
        code = "let isPrivate = tab.isPrivate\n" + "step()\n" * 8 + 'Diagnostics.log(.video, "On \\(url.host())")\n'
        self.assertEqual(len(findings(code)), 1)

    def test_an_add_ons_name_outside_the_tabs_files_passes(self):
        self.assertEqual(findings('Diagnostics.log(.engine, "Userscript \\(record.name) installed")\n'), [])

    def test_the_allow_list_covers_one_call_and_goes_stale(self):
        code = 'Diagnostics.log(\n    .storage, "Catalog \\(url.host() ?? "")")\n'
        entry = 'Browser/Player.swift | .storage, "Catalog \\(url.host() ?? "")" | the catalog\'s address\n'
        self.assertEqual(findings(code, allow=entry), [])
        self.assertIn("matches nothing any more", findings("", allow=entry)[0])
        self.assertIn("not `path", findings("", allow="Browser/Player.swift | no reason\n")[0])


if __name__ == "__main__":
    unittest.main()
