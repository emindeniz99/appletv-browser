"""Tests for alerts.py: what the phone's screen list needs from a system alert. A question only the
Siri Remote may answer must not be one (its `tvOnly.` identifiers never reach the buttons), and an
alert whose buttons carry the page's words must be marked, or those words reach a phone while a
private tab is on screen (docs/remote.md, The screen list)."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("alerts", pathlib.Path(__file__).with_name("alerts.py"))
alerts = importlib.util.module_from_spec(spec)
spec.loader.exec_module(alerts)


def check(source: str, allow: str = "") -> list[str]:
    return alerts.problems({"Browser/UI/Test.swift": source}, allow)


SELECT = """
    private func presentSelect(options: [String], selected: Int) {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        for (index, option) in options.enumerated() {
            sheet.addAction(
                UIAlertAction(title: index == selected ? "✓  \\(option)" : option, style: .default) { _ in })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        MARK
        present(sheet, animated: true)
    }

    private func other() {}
"""


class AlertsTests(unittest.TestCase):
    def test_system_alerts_with_the_apps_words_pass(self):
        # The app's questions are tvOS's own alerts again; a phone presses them (SystemAlertPress).
        self.assertEqual(check('let alert = UIAlertController(title: "Hi", message: nil, preferredStyle: .alert)\n'), [])
        self.assertEqual(check('alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))\n'), [])
        self.assertEqual(check('alert.addAction(UIAlertAction(title: "OK", style: .cancel))\n'), [])
        self.assertEqual(check('        .alert("Clear Cache?", isPresented: $confirm) {\n'), [])
        self.assertEqual(check("        .confirmationDialog(\n"), [])

    def test_a_question_only_the_siri_remote_answers_must_not_be_a_system_alert(self):
        source = (
            '        .alert("Allow a new phone?", isPresented: $asking) {\n'
            '            Button("Allow") {}.accessibilityIdentifier("tvOnly.approval.allow")\n'
            "        }\n")
        found = check(source)
        self.assertEqual(len(found), 1)
        self.assertIn("Browser/UI/Test.swift:1", found[0])
        self.assertIn("tvOnly.", found[0])
        uikit = 'let a = UIAlertController(title: nil)\nlet id = "tvOnly.share.once"\n'
        self.assertEqual(len(check(uikit)), 1)
        # A comment that names the prefix is not an identifier.
        self.assertEqual(check('// buttons start with "tvOnly." here\n.alert("Hi", isPresented: $x) {}\n'), [])

    def test_page_words_need_the_mark(self):
        unmarked = check(SELECT.replace("MARK", ""))
        self.assertEqual(len(unmarked), 1, unmarked)
        self.assertIn("Browser/UI/Test.swift:6", unmarked[0])
        self.assertIn("markPageWords", unmarked[0])
        self.assertEqual(check(SELECT.replace("MARK", "SystemAlertPress.markPageWords(sheet)")), [])
        # The mark in another function does not count.
        elsewhere = SELECT.replace("MARK", "").replace(
            "private func other() {}", "private func other() { SystemAlertPress.markPageWords(x) }")
        self.assertEqual(len(check(elsewhere)), 1)
        # A plain variable or an interpolated literal is not the app's words either.
        self.assertEqual(len(check("UIAlertAction(title: title, style: .default)\n")), 1)
        self.assertEqual(len(check('UIAlertAction(title: "Open \\(name)", style: .default)\n')), 1)

    def test_what_only_looks_like_one_passes(self):
        self.assertEqual(check("run(.alert(message: message), from: frame, answer: answer)\n"), [])
        self.assertEqual(check("if let alert = top as? UIAlertController {\n"), [])
        self.assertEqual(check("// UIAlertAction(title: option, style: .default)\n"), [])

    def test_an_allowed_use_passes_and_a_stale_entry_fails(self):
        line = "UIAlertAction(title: title, style: .default)"
        allow = f"# Why it stays.\nBrowser/UI/Test.swift | {line}\n"
        self.assertEqual(check(f"    {line}\n", allow), [])
        stale = check("", allow)
        self.assertEqual(len(stale), 1)
        self.assertIn("matches nothing now", stale[0])

    def test_the_app_passes(self):
        sources = {
            str(path.relative_to(alerts.ROOT)): path.read_text(encoding="utf-8")
            for path in sorted((alerts.ROOT / "Browser").rglob("*.swift"))
        }
        self.assertEqual(alerts.problems(sources, alerts.ALLOW.read_text(encoding="utf-8")), [])

    def test_the_app_without_its_marks_fails(self):
        # Proves the rule reaches the app's real <select> lists, not only the samples above: each
        # mark the app carries guards one list, so taking the marks out finds one problem per mark.
        # Counted from the sources, not written down, so a new marked list (Video Streams,
        # 2026-12-18) does not fail this test on main while every gate passed.
        originals = {
            str(path.relative_to(alerts.ROOT)): path.read_text(encoding="utf-8")
            for path in sorted((alerts.ROOT / "Browser").rglob("*.swift"))
        }
        marks = sum(text.count(alerts.MARK) for text in originals.values())
        self.assertGreater(marks, 0)
        sources = {path: text.replace(alerts.MARK, "_(") for path, text in originals.items()}
        found = alerts.problems(sources, alerts.ALLOW.read_text(encoding="utf-8"))
        self.assertEqual(len(found), marks, found)


if __name__ == "__main__":
    unittest.main()
