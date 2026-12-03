"""Tests for pending-page.py: a site's choice read for WebKit's url, or the tab's address, while a
load the page started waits, is the choice of whatever site the page named, so the lint must find
each such read that no one has said is right
(docs/bugs/2026-12-03-rule-guard-names-pending-site.md)."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("pending_page", pathlib.Path(__file__).with_name("pending-page.py"))
pending_page = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pending_page)


def checkout(code: str, name: str = "BrowserTab.swift", allow: str = "") -> tuple[pathlib.Path, pathlib.Path]:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "Browser" / "Browser").mkdir(parents=True)
    (root / "Browser" / "Browser" / name).write_text(code)
    path = root / "pending-page.allow"
    path.write_text(allow)
    return root, path


class PendingPageTests(unittest.TestCase):
    # The lines as they were on main before 2026-12-04: each let a page borrow a site's choice.
    def test_the_reads_the_audit_found_are_findings(self):
        for code in (
            "askAboutOverBroadRules(report, on: webView.url ?? url)\n",
            "let sitePopups = settings.sitePreferences(for: self.url ?? webView.url, isPrivate: isPrivate).popups\n",
            "allowsAutoplay: settings.sitePreferences(for: webView.url ?? url, isPrivate: isPrivate).allowsAutoplay,\n",
            "let pageURL = tab.webView?.url ?? tab.url\n",
        ):
            with self.subTest(code=code):
                found = pending_page.findings(*checkout(code))
                self.assertEqual(len(found), 1, found)
                self.assertTrue(found[0].startswith("Browser/Browser/BrowserTab.swift:1:"), found)

    def test_the_page_on_screen_passes(self):
        code = (
            "guard shownPage.shows(report.page) else { return }\n"
            "let allowed = shownPage.allows { settings.sitePreferences(for: $0, isPrivate: isPrivate).popups }\n"
            "let player = settings.fullScreenPlayer(for: committedPage, isPrivate: isPrivate)\n"
        )
        self.assertEqual(pending_page.findings(*checkout(code)), [])

    def test_a_bare_url_is_the_tabs_address_only_in_the_tab(self):
        code = "zoom = settings.zoom(for: url, isPrivate: isPrivate)\n"
        self.assertEqual(len(pending_page.findings(*checkout(code))), 1)
        self.assertEqual(pending_page.findings(*checkout(code, name="Other.swift")), [])
        self.assertEqual(len(pending_page.findings(*checkout(code.replace("url", "tab.url"), name="Other.swift"))), 1)

    def test_a_listed_line_passes_and_a_stale_entry_is_a_finding(self):
        code = "var injected = settings.reading(for: webView.url, isPrivate: isPrivate)\n"
        line = code.strip()
        listed = f"Browser/Browser/BrowserTab.swift | {line} | at the commit, url is the new page\n"
        self.assertEqual(pending_page.findings(*checkout(code, allow=listed)), [])
        stale = pending_page.findings(*checkout("let x = 1\n", allow=listed))
        self.assertEqual(len(stale), 1)
        self.assertIn("matches nothing any more", stale[0])

    def test_each_entry_covers_one_occurrence(self):
        code = "settings.reading(for: webView.url, isPrivate: isPrivate)\n" * 2
        listed = "Browser/Browser/BrowserTab.swift | settings.reading(for: webView.url, isPrivate: isPrivate) | why\n"
        self.assertEqual(len(pending_page.findings(*checkout(code, allow=listed))), 1)

    def test_an_entry_without_a_reason_is_a_finding(self):
        code = "settings.reading(for: webView.url, isPrivate: isPrivate)\n"
        listed = "Browser/Browser/BrowserTab.swift | settings.reading(for: webView.url, isPrivate: isPrivate)\n"
        self.assertTrue(any("not `path |" in line for line in pending_page.findings(*checkout(code, allow=listed))))

    def test_this_checkout_passes(self):
        self.assertEqual(pending_page.findings(pending_page.ROOT, pending_page.ALLOW), [])


if __name__ == "__main__":
    unittest.main()
