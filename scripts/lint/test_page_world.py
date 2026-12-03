"""Tests for page-world.py. A script of the browser's in a page's own world hands the page what it
holds whenever the page prepared the window first (a frame before its first document) or walks
`caller` up to it, so each such script must be one the tests try in a prepared frame, and no name
made once and kept may go into one: two sites would compare it
(docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md)."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("page_world", pathlib.Path(__file__).with_name("page-world.py"))
page_world = importlib.util.module_from_spec(spec)
spec.loader.exec_module(page_world)

TESTS = {
    "BrowserUITests/PageIsolationTests.swift": (
        "final class PageIsolationTests: XCTestCase {\n    func testAPreparedFrame() throws {}\n}\n"),
}
SHIM = '                page: PageScripts.videoShim(channel: channel, sessionChain: true),'
NEW = '            scripts.append(PageScript(source: source, injectionTime: 0, mainFrameOnly: false, world: .page))'


def check(source: str, allow: str = "", path: str = "Browser/Browser/Test.swift") -> list[str]:
    return page_world.problems({path: source}, TESTS, allow)


class PageWorldTests(unittest.TestCase):
    def test_a_new_page_world_script_must_be_listed(self):
        # The shim of 2026-12-01 was never tried in a prepared frame; a new script must name its test.
        found = check(NEW + "\n")
        self.assertEqual(len(found), 1)
        self.assertIn("Browser/Browser/Test.swift:1: a script in the page's world", found[0])
        self.assertEqual(check(SHIM + "\n"), [check(SHIM + "\n")[0]])
        self.assertIn("the video shim", check(SHIM + "\n")[0])

    def test_a_listed_script_names_a_test_that_exists(self):
        allow = f"Browser/Browser/Test.swift | {NEW.strip()} | test: PageIsolationTests/testAPreparedFrame\n"
        self.assertEqual(check(NEW + "\n", allow), [])
        missing = allow.replace("testAPreparedFrame", "testGone")
        self.assertEqual(
            check(NEW + "\n", missing), ["scripts/lint/page-world.allow:1: no test PageIsolationTests/testGone (as <Class>/<test>)"])

    def test_a_reason_stands_for_a_test(self):
        # The main frame's first document is the app's: a page cannot prepare its window.
        allow = f"Browser/Browser/Test.swift | {NEW.strip()} | the main frame only: no page holds its window first\n"
        self.assertEqual(check(NEW + "\n", allow), [])

    def test_a_launch_wide_random_fails(self):
        # The video channel and the userscripts' token were exactly this, until 2026-12-04.
        for line in [
            '    static let videoChannel = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()',
            "    @ObservationIgnored let launchToken = UserscriptLibrary.random()",
            '    @ObservationIgnored private lazy var pageValueEvent = "wbpv" + UserscriptLibrary.random()',
            "        static let token = Int.random(in: 0..<100)",
        ]:
            with self.subTest(line=line):
                found = check(line + "\n")
                self.assertEqual(len(found), 1, found)
                self.assertIn("a random value kept beyond one page load", found[0])

    def test_locals_view_state_and_javascript_are_not_kept_values(self):
        self.assertEqual(check("        let id = UUID().uuidString\n"), [])
        self.assertEqual(check("    @State private var dismissalID = UUID()\n"), [])
        self.assertEqual(check("          var frame = Math.random().toString(36).slice(2);\n"), [])
        self.assertEqual(check("    /// static let channel = UUID() was the bug.\n"), [])

    def test_an_entry_that_matches_nothing_is_a_finding(self):
        allow = "Browser/Browser/Test.swift | static let gone = UUID() | never in a page\n"
        self.assertEqual(
            check("", allow), ["scripts/lint/page-world.allow:1: matches nothing now: Browser/Browser/Test.swift | static let gone = UUID()"])

    def test_a_malformed_entry_is_a_finding(self):
        self.assertEqual(
            check("", "Browser/Browser/Test.swift | no reason\n"),
            ["scripts/lint/page-world.allow:1: not `path | line | why`: Browser/Browser/Test.swift | no reason"])


if __name__ == "__main__":
    unittest.main()
