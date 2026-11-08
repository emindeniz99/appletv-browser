import BrowserCore
import Foundation
import Testing

/// uBlock's "filters.txt" is mostly `!#include` lines and its lists hold rules for other browsers behind `!#if`.
/// Read as plain text, the main uBlock list loses most of its rules and every list gets both sides of each
/// condition, including fixes meant for Firefox only. The expiry line sets how often the TV fetches each list.
@Suite struct FilterListTextTests {
    @Test(
        "Expires lines in the forms the default lists use",
        arguments: [
            ("! Expires: 4 days (update frequency)", 345_600), ("! Expires: 5 days", 432_000),
            ("! Expires: 8 hours", 28_800), ("! Expires: 1 day", 86_400), ("!Expires: 12 hours", 43_200),
        ] as [(String, Double)])
    func expiry(line: String, seconds: Double) {
        #expect(FilterListText.expiry(in: "[Adblock Plus 2.0]\n! Title: X\n\(line)\n||ads.test^") == seconds)
    }

    @Test("A missing or odd expiry gives nothing, and extremes are held between an hour and two weeks")
    func expiryLimits() {
        #expect(FilterListText.expiry(in: "! Title: X\n||a.test^") == nil)
        #expect(FilterListText.expiry(in: "! Expires: soon") == nil)
        #expect(FilterListText.expiry(in: "! Expires: 3 fortnights") == nil)
        #expect(FilterListText.expiry(in: "! Expires: 5 minutes") == nil)
        #expect(FilterListText.expiry(in: "! Expires: 0.1 hours") == 3_600)
        #expect(FilterListText.expiry(in: "! Expires: 90 days") == 14.0 * 86_400)
        // Only the header counts: a rule list's 61st line is not its header.
        let late = String(repeating: "||x.test^\n", count: 60) + "! Expires: 1 day"
        #expect(FilterListText.expiry(in: late) == nil)
    }

    @Test(
        "Conditions are read for WebKit on a TV: Safari yes, everything else no",
        arguments: [
            ("env_safari", true), ("env_firefox", false), ("!env_mobile", true), ("!env_safari", false),
            ("env_chromium || env_safari", true), ("env_safari && !cap_html_filtering", true),
            ("(env_firefox || env_chromium) && env_safari", false), ("!(env_firefox || env_mobile)", true),
            ("cap_html_filtering", false), ("env_safari &&", false), ("(env_safari", false), ("", false),
        ] as [(String, Bool)])
    func conditions(condition: String, expected: Bool) {
        #expect(FilterListText.evaluateCondition(condition) == expected)
    }

    @Test("Only the branches that are on remain, nested ones included, with the directives gone")
    func branches() {
        let text = """
            ||always.test^
            !#if env_firefox
            ||firefox.test^
            !#else
            ||other.test^
            !#if !env_mobile
            ||desktop.test^
            !#endif
            !#endif
            !#if env_mobile
            !#include filters-mobile.txt
            !#endif
            !#include filters-2026.txt
            """
        #expect(
            FilterListText.evaluate(text) == [
                .text("||always.test^"), .text("||other.test^"), .text("||desktop.test^"),
                .include("filters-2026.txt"),
            ])
    }

    @Test("Includes are fetched in place, from the list's folder only, and one that fails sinks the whole list")
    func includes() async throws {
        let base = URL(string: "https://lists.test/filters/filters.txt")!
        let files = [
            "https://lists.test/filters/filters-2026.txt": "||y2026.test^\n!#if env_firefox\n||ff.test^\n!#endif"
        ]
        let fetched = try await FilterListText.expand(
            "||main.test^\n!#include filters-2026.txt\n||end.test^", base: base
        ) { url in
            guard let text = files[url.absoluteString] else { throw URLError(.fileDoesNotExist) }
            return text
        }
        #expect(fetched == "||main.test^\n||y2026.test^\n||end.test^")

        await #expect(throws: (any Error).self) {
            try await FilterListText.expand("!#include missing.txt", base: base) { _ in
                throw URLError(.badServerResponse)
            }
        }
        #expect(FilterListText.includeURL("../secret.txt", base: base) == nil)
        #expect(FilterListText.includeURL("https://evil.test/x.txt", base: base) == nil)
        #expect(FilterListText.includeURL("x.txt", base: base)?.absoluteString == "https://lists.test/filters/x.txt")
    }

    /// Web Annoyances Ultralist (AdGuard's catalog, id 201) is nothing but `!#include filters/…`
    /// lines. Refusing a subfolder made the list fail, and with it every list of its group
    /// (docs/bugs/2026-11-08-list-never-took-effect.md). uBlock Origin allows anything below the
    /// list's folder.
    @Test("An include may name a file in a folder below the list's, and never one outside it")
    func includeSubfolder() {
        let base = URL(string: "https://lists.test/filters/ultralist.txt")!
        #expect(
            FilterListText.includeURL("filters/modal_filters.txt", base: base)?.absoluteString
                == "https://lists.test/filters/filters/modal_filters.txt")
        for escape in [
            "sub/../../x.txt", "/x.txt", "sub//x.txt", "./x.txt", "sub/./x.txt", "%2e%2e/x.txt", "sub/%2E%2E/x.txt",
            "//evil.test/x.txt",
        ] {
            #expect(FilterListText.includeURL(escape, base: base) == nil, "\(escape)")
        }
    }

    @Test("An include that includes itself stops at the depth limit instead of looping")
    func includeLoop() async {
        let base = URL(string: "https://lists.test/a.txt")!
        await #expect(throws: FilterListText.IncludeError.self) {
            try await FilterListText.expand("!#include a.txt", base: base) { _ in "!#include a.txt" }
        }
    }

    @Test("Rule lines are counted without comments, blank lines or the banner")
    func ruleCount() {
        #expect(FilterListText.ruleCount(in: "[Adblock Plus 2.0]\n! c\n\n||a.test^\n  \n##.ad\n@@||b.test^") == 3)
        #expect(FilterListText.header("Version", in: "! Title: T\n! Version: 202611071030\n||a^") == "202611071030")
    }
}
