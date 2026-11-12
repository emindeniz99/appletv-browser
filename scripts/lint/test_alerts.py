"""Tests for alerts.py: a system alert in the app must fail the lint, or a phone shows buttons that do
nothing when pressed (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md)."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("alerts", pathlib.Path(__file__).with_name("alerts.py"))
alerts = importlib.util.module_from_spec(spec)
spec.loader.exec_module(alerts)


def check(source: str, allow: str = "") -> list[str]:
    return alerts.problems({"Browser/UI/Test.swift": source}, allow)


class AlertsTests(unittest.TestCase):
    def test_a_uikit_alert_is_a_finding(self):
        found = check('let alert = UIAlertController(title: "Hi", message: nil, preferredStyle: .alert)\n')
        self.assertEqual(len(found), 1)
        self.assertIn("Browser/UI/Test.swift:1", found[0])
        self.assertIn("TVDialog", found[0])
        self.assertEqual(len(check("alert.addAction(UIAlertAction(title: ok, style: .default))\n")), 1)
        self.assertEqual(len(check("let sheet = UIAlertController.init(title: nil)\n")), 1)

    def test_swiftuis_alert_and_dialog_are_findings(self):
        # On tvOS both present a UIAlertController: the same dead buttons on the phone.
        self.assertEqual(len(check('        .alert("Clear Cache?", isPresented: $confirm) {\n')), 1)
        self.assertEqual(len(check("        .confirmationDialog(\n")), 1)
        self.assertEqual(len(check('Text("x").alert("Hi", isPresented: $shown) {}\n')), 1)
        self.assertEqual(len(check("        }.actionSheet(isPresented: $shown) {\n")), 1)

    def test_what_only_looks_like_one_passes(self):
        # A JavaScriptDialog case, a type check on an alert a system framework shows, comments.
        self.assertEqual(check("run(.alert(message: message), from: frame, answer: answer)\n"), [])
        self.assertEqual(check("if let alert = top as? UIAlertController {\n"), [])
        self.assertEqual(check("// SwiftUI, not UIAlertController(...) or .alert(...)\n"), [])
        self.assertEqual(check("present(TVDialog(title: t, actions: [.cancel()]))\n"), [])

    def test_an_allowed_use_passes_and_a_stale_entry_fails(self):
        line = "let alert = UIAlertController(title: nil, message: nil, preferredStyle: .alert)"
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


if __name__ == "__main__":
    unittest.main()
