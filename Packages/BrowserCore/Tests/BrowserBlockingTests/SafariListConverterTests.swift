import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// The TV converts lists with the same code and options the build uses, so a list refreshed on the TV
/// blocks what the bundled one did. Safari 26 matters: under the library's default (Safari 13) `:has()`
/// is not native and a group may hold 50,000 rules instead of 150,000.
@Suite struct SafariListConverterTests {
    private func rules(_ json: String) throws -> [[String: Any]] {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
    }

    @Test("A network rule and a cosmetic rule become WebKit rules")
    func converts() async throws {
        let result = try await SafariListConverter(library: nil).convert("||ads.example.com^\nexample.com##.banner")
        let rules = try rules(result.json)
        #expect(result.rules == 2)
        #expect(rules.count == 2)
        let types = rules.compactMap { ($0["action"] as? [String: Any])?["type"] as? String }
        #expect(Set(types) == ["block", "css-display-none"])
    }

    @Test("Rules are written for Safari 26: :has() is a native selector there")
    func safariVersion() throws {
        let result = SafariListConverter.convertNow("example.com##div:has(> a.sponsored)", library: nil)
        #expect(result.rules == 1)
        let selector = try rules(result.json).first.flatMap { ($0["action"] as? [String: Any])?["selector"] as? String }
        #expect(selector == "div:has(> a.sponsored)")
    }

    /// uBlock Unbreak turns Peter Lowe's `||ads.pinterest.com^` into a third-party-only rule. The
    /// converter's own `$badfilter` matching ignored `$3p` and dropped both, so the TV blocked the
    /// host nowhere, where uBlock Origin and AdGuard block it on every other site.
    @Test("A $badfilter cancels the rule it names, not the third-party rule written to replace it")
    func badfilterKeepsThirdPartyReplacement() throws {
        let text = "||ads.pinterest.com^\n||ads.pinterest.com^$badfilter\n||ads.pinterest.com^$3p"
        let converted = try rules(SafariListConverter.convertNow(text, library: nil).json)
        #expect(converted.count == 1)
        let trigger = try #require(converted.first?["trigger"] as? [String: Any])
        #expect((trigger["url-filter"] as? String)?.contains("ads\\.pinterest\\.com") == true)
        #expect(trigger["load-type"] as? [String] == ["third-party"])
    }

    @Test("A $badfilter still cancels exactly its rule, whatever the alias, and leaves other rules alone")
    func badfilterCancelsItsRule() throws {
        let text = [
            "||ads.tiktok.com^", "||ads.tiktok.com^$badfilter", "||tracker.example^$third-party",
            "||tracker.example^$3p,badfilter", "||tracker.example/pixel^$script", "||kept.example^",
        ].joined(separator: "\n")
        let converted = try rules(SafariListConverter.convertNow(text, library: nil).json)
        let filters = converted.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        #expect(!filters.contains { $0.contains("tiktok") })
        #expect(!filters.contains { $0.hasSuffix("tracker\\.example[/:]") }, "\(filters)")
        #expect(filters.contains { $0.contains("tracker\\.example\\/pixel") })
        #expect(filters.contains { $0.contains("kept\\.example") })
    }

    /// The converter joins up to 250 hiding selectors of the same sites into one WebKit rule, and
    /// WebKit drops a rule whose selector list does not parse, every selector in it included. One
    /// uBO-only `:remove-attr()` among a site's rules took its other hiding rules with it (on the
    /// 2026-11-08 lists, 344 such selectors took 520 valid ones).
    @Test("A selector WebKit cannot parse never joins the others: it goes to Extended CSS or is dropped")
    func rejectedSelectorsStayOutOfTheJSON() throws {
        let text = [
            "example.com##.a", "example.com##.b", "example.com##.c:remove-attr(href)",
            "example.com##^script:has-text(ad)",
            "example.com##div:has(span:matches-css-before(content: /Ad/))", "example.com##.nav {top:0;}",
            "example.com##div:has(> div:has(> .ad))",
        ].joined(separator: "\n")
        let result = SafariListConverter.convertNow(text, library: nil)
        let selectors = try rules(result.json).compactMap {
            ($0["action"] as? [String: Any])?["selector"] as? String
        }
        let joined = selectors.joined(separator: " | ")
        #expect(joined.contains(".a") && joined.contains(".b"), "\(selectors)")
        #expect(!joined.contains("remove-attr") && !joined.contains("^script") && !joined.contains("matches-css"))
        #expect(!joined.contains("{") && !joined.contains(":has(> div:has("), "\(selectors)")
        #expect(result.advanced.contains("example.com#$#.nav {top:0;}"))
        #expect(result.advanced.contains("example.com#?#div:has(span:matches-css-before(content: /Ad/))"))
    }

    /// WebKit's rules cannot change an address, so these would only be counted as errors; and one read as a block
    /// would block the page it was written to clean.
    @Test("A $removeparam rule for pages goes to the advanced rules as written, and never to WebKit's")
    func removeparam() {
        let page = "||shop.example^$doc,removeparam=s"
        let result = SafariListConverter.convertNow(
            "\(page)\n||cdn.example^$xhr,removeparam=ad\nshop.example#$#p { color: red }\n||ads.example^", library: nil)
        #expect(result.rules == 1)
        #expect(!result.json.contains("shop"))
        #expect(result.advanced.split(separator: "\n").last.map(String.init) == page)
        #expect(result.advancedRules == 2)
        #expect(result.errors == 1)
        #expect(SafariListConverter.convertNow(page, library: nil).advanced == page)
    }

    /// `$redirect-rule` names a stand-in for a request some other rule blocks. Alone it blocks nothing.
    @Test("A $redirect-rule never becomes a block")
    func redirectRule() {
        #expect(
            SafariListConverter.convertNow("||cdn.example/ad.js$script,redirect-rule=noopjs", library: nil).rules == 0)
    }

    /// WebKit counts a frame's page as a document, so without a load context a rule meant for windows
    /// took embedded frames too. A rule that names frames beside `$popup` keeps them.
    @Test(
        "A $popup rule is for windows alone, unless it also names frames or documents",
        arguments: [
            ("||ads.example^$popup", ["top-frame"]), ("||ads.example^$popup,third-party", ["top-frame"]),
            ("*$popup,3p,domain=site.example", ["top-frame"]), ("||ads.example^$popup,script", ["top-frame"]),
            ("||ads.example^$popup,~subdocument", ["top-frame"]), ("@@||ads.example^$popup", ["top-frame"]),
            ("||ads.example^$popup,subdocument", nil), ("||ads.example^$frame,xhr,popup", nil),
            ("||ads.example^$document,popup", nil), ("||ads.example^$document", nil),
            ("||ads.example^$subdocument", ["child-frame"]), ("||ads.example^", nil),
        ] as [(String, [String]?)])
    func popupRules(rule: String, context: [String]?) throws {
        let converted = try rules(SafariListConverter.convertNow(rule, library: nil).json)
        #expect(converted.count == 1)
        let trigger = try #require(converted.first?["trigger"] as? [String: Any])
        #expect(trigger["load-context"] as? [String] == context)
        if rule.contains("popup") { #expect(trigger["resource-type"] as? [String] == ["document"]) }
    }

    @Test("The lines that crash the converter are dropped, and the rest still convert")
    func crashLinesDropped() throws {
        let text = "[##.x\nexample.com#%#//scriptlet(\n||ads.example.com^"
        let result = SafariListConverter.convertNow(text, library: nil)
        #expect(result.rules == 1)
    }
}
