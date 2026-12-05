"""Tests for tv-only.py: a view with `tvOnly.` identifiers must be a question the phone remote knows
is up, or a paired phone still gets the screen's other controls while it shows, and the prefix
alone once let the install sheet's own buttons through
(docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md)."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("tv_only", pathlib.Path(__file__).with_name("tv-only.py"))
tv_only = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tv_only)

SHEET = """struct NewSheetView: View {
    var body: some View {
        Button("Install") {}
            .accessibilityIdentifier("tvOnly.newSheet.install")
    }
}
"""

QUESTIONS = """final class TVQuestions {
    func ask(in browser: BrowserViewController) -> Bool {
        present(
            NewSheetView(rules: 3) { [weak self] allowed in
                self?.close {}
            }, in: browser, tvOnly: true)
        return true
    }

    private func present<Content: View>(_ view: Content, in browser: BrowserViewController, tvOnly: Bool) {
        PhoneScreen.top(of: browser).present(host, animated: true)
    }
}
"""

PHONE = """final class PhoneRemote {
    private func askApproval(_ id: Int) {
        let host = UIHostingController(rootView: NewSheetView(name: name) { _ in })
        approvalQuestions[id] = host
        PhoneScreen.top(of: browser).present(host, animated: true)
    }

    private func other() {
        let host = UIHostingController(rootView: OtherView())
        present(host, animated: true)
    }
}
"""


def check(sources: dict[str, str], allow: str = "") -> list[str]:
    return tv_only.problems(sources, allow)


class TVOnlyTests(unittest.TestCase):
    def test_an_unmarked_view_with_tv_only_identifiers_fails(self):
        # Shown some other way (a panel, a NavigationLink), the phone remote would not know it is
        # up: the phones would get the screen's other controls and their commands would run.
        found = check({"Browser/UI/NewSheet.swift": SHEET})
        self.assertEqual(len(found), 1)
        self.assertIn("Browser/UI/NewSheet.swift:4: `tvOnly.newSheet.install` in NewSheetView", found[0])

    def test_a_marked_view_passes(self):
        marked = SHEET.replace("    }\n}\n", "        .tvOnlyQuestion()\n    }\n}\n")
        self.assertEqual(check({"Browser/UI/NewSheet.swift": marked}), [])

    def test_the_mark_counts_only_in_the_view_that_holds_the_identifier(self):
        other = SHEET + "\nstruct Other: View {\n    var body: some View { Text(\"\").tvOnlyQuestion() }\n}\n"
        self.assertEqual(len(check({"Browser/UI/NewSheet.swift": other})), 1)

    def test_a_view_tv_questions_presents_as_tv_only_passes(self):
        self.assertEqual(check({"Browser/UI/NewSheet.swift": SHEET, tv_only.TV_QUESTIONS: QUESTIONS}), [])

    def test_a_tv_questions_presentation_that_is_not_tv_only_does_not_count(self):
        shared = QUESTIONS.replace("tvOnly: true", "tvOnly: false")
        self.assertEqual(len(check({"Browser/UI/NewSheet.swift": SHEET, tv_only.TV_QUESTIONS: shared})), 1)

    def test_a_view_phone_remote_holds_as_a_question_passes(self):
        self.assertEqual(check({"Browser/UI/NewSheet.swift": SHEET, tv_only.PHONE_REMOTE: PHONE}), [])

    def test_phone_remote_presenting_it_without_holding_it_does_not_count(self):
        loose = PHONE.replace("approvalQuestions[id] = host\n", "")
        self.assertEqual(len(check({"Browser/UI/NewSheet.swift": SHEET, tv_only.PHONE_REMOTE: loose})), 1)

    def test_a_lone_control_on_the_allow_list_passes_and_a_stale_entry_fails(self):
        allow = "# why\nBrowser/UI/NewSheet.swift | tvOnly.newSheet.install\n"
        self.assertEqual(check({"Browser/UI/NewSheet.swift": SHEET}, allow), [])
        stale = check({"Browser/UI/NewSheet.swift": SHEET.replace("tvOnly.", "plain.")}, allow)
        self.assertEqual(stale, ["scripts/lint/tv-only.allow:2: matches nothing now: "
                                 "Browser/UI/NewSheet.swift | tvOnly.newSheet.install"])

    def test_the_apps_own_views_pass(self):
        # Every TV-only surface the app has today goes through the rule; a new one must too.
        self.assertEqual(tv_only.main(), 0)


if __name__ == "__main__":
    unittest.main()
