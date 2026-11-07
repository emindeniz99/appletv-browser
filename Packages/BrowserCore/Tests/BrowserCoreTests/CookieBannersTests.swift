import BrowserCore
import Foundation
import Testing

/// Cookie banners are answered by autoconsent running in every frame. Each frame must get the rules that can
/// apply to it, and only those: a site rule that never reaches its site leaves the banner up, and the whole
/// 470 KB set in every frame would cost the TV on every page. The choice must be autoconsent's own.
@Suite struct CookieBannerRulesTests {
    /// Generic rule 0, frame-only rule 1 (run context 1) for consent.example, and site rule 2 for news.test.
    private let fixture = Data(
        #"""
        {"v": 1, "s": ["#a", "#b", "#c", "#d"],
         "r": [
          [1, "generic", 0, "", 0, [0], [{"e": 0}], [{"v": 0}], [{"k": 1}], [], {}],
          [1, "frame", 0, "consent\\.example", 1, [], [{"e": 2}], [], [], [], {}],
          [1, "site", 0, "^https?://(www\\.)?news\\.test/", 22, [], [{"if": {"v": 3}, "then": [{"k": 3}]}], [], [], [], {}]
         ],
         "index": {"genericRuleRange": [0, 1], "frameRuleRange": [1, 2], "specificRuleRange": [2, 3],
                   "genericStringEnd": 2, "frameStringEnd": 3}}
        """#.utf8)

    private func decode(_ json: String) throws -> (strings: [String], names: [String]) {
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let rules = try #require(object["r"] as? [[Any]])
        return (try #require(object["s"] as? [String]), rules.compactMap { $0[1] as? String })
    }

    @Test("A main frame no site rule matches gets the generic rules and their strings")
    func genericOnly() throws {
        let rules = try #require(CookieBannerRules(json: fixture))
        let chosen = try decode(rules.rulesJSON(url: "https://example.com/", isMainFrame: true))
        #expect(chosen.names == ["generic"])
        #expect(chosen.strings == ["#a", "#b"])
    }

    @Test("A main frame on a site with a rule gets it too, with unused strings blanked but kept in place")
    func siteRule() throws {
        let rules = try #require(CookieBannerRules(json: fixture))
        let chosen = try decode(rules.rulesJSON(url: "https://www.news.test/story?id=1", isMainFrame: true))
        #expect(chosen.names == ["generic", "site"])
        #expect(chosen.strings == ["#a", "#b", "", "#d"])
    }

    @Test("A frame gets only frame rules that match its address; main-frame-only rules never reach it")
    func frames() throws {
        let rules = try #require(CookieBannerRules(json: fixture))
        let consent = try decode(rules.rulesJSON(url: "https://consent.example/form", isMainFrame: false))
        #expect(consent.names == ["frame"])
        #expect(consent.strings == ["", "", "#c"])
        let other = try decode(rules.rulesJSON(url: "https://ads.example/frame", isMainFrame: false))
        #expect(other.names.isEmpty)
        #expect(other.strings.isEmpty)
        let site = try decode(rules.rulesJSON(url: "https://news.test/", isMainFrame: false))
        #expect(!site.names.contains("site"))
    }

    @Test("The vendored rule set reads, and BBC's own rule reaches bbc.co.uk but not other sites")
    func vendoredRules() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/Autoconsent/compact-rules.json")
        let rules = try #require(CookieBannerRules(json: try Data(contentsOf: file)))
        let bbc = try decode(rules.rulesJSON(url: "https://www.bbc.co.uk/news", isMainFrame: true))
        #expect(bbc.names.contains("bbc.com"))
        let plain = try decode(rules.rulesJSON(url: "https://example.com/", isMainFrame: true))
        #expect(!plain.names.contains("bbc.com"))
        #expect(plain.names.count > 100)
    }
}

/// The app answers autoconsent's messages as its extension's background worker would. Opting out must be the
/// default, a popup no rule knows must only ever get "reject", and the log must never hold a private page.
@Suite struct CookieBannerMessageTests {
    @Test("Messages read as autoconsent sends them; unknown ones are ignored, not errors")
    func reading() {
        #expect(
            CookieBannerMessage(body: ["type": "init", "url": "https://a.test/"]) == .initialize(url: "https://a.test/")
        )
        #expect(
            CookieBannerMessage(body: ["type": "eval", "id": "7", "code": "(() => 1)()"])
                == .evaluate(id: "7", code: "(() => 1)()"))
        #expect(
            CookieBannerMessage(body: [
                "type": "autoconsentDone", "cmp": "Didomi", "isCosmetic": false, "duration": 812.4, "totalClicks": 2,
            ]) == .done(cmp: "Didomi", isCosmetic: false, milliseconds: 812, clicks: 2))
        #expect(CookieBannerMessage(body: ["type": "report"]) == .other)
        #expect(CookieBannerMessage(body: "init") == nil)
        #expect(CookieBannerMessage(body: ["type": "eval", "id": "7"]) == nil)
    }

    @Test("A duration no page should send is clamped, never a crash")
    func oddDurations() {
        // The message comes from a script running in the page; a number Int cannot hold
        // trapped the conversion and took the app down.
        func done(_ duration: Double) -> CookieBannerMessage? {
            CookieBannerMessage(body: ["type": "autoconsentDone", "cmp": "X", "duration": duration])
        }
        #expect(done(1e300) == .done(cmp: "X", isCosmetic: false, milliseconds: Int.max, clicks: 0))
        #expect(done(-.infinity) == .done(cmp: "X", isCosmetic: false, milliseconds: Int.min, clicks: 0))
        #expect(done(.nan) == .done(cmp: "X", isCosmetic: false, milliseconds: 0, clicks: 0))
    }

    @Test("The init answer opts out by itself and lets heuristics click only reject")
    func initAnswer() throws {
        let script = CookieBannerMessage.initResponse(rulesJSON: #"{"v":1,"s":[],"r":[]}"#)
        #expect(script.contains("type: 'initResp'"))
        #expect(script.contains(#""autoAction":"optOut""#))
        #expect(script.contains(#""heuristicMode":"reject""#))
        #expect(script.contains(#"compact: {"v":1,"s":[],"r":[]}"#))
    }

    @Test("An eval answers a boolean, and a throwing snippet counts as false")
    func evaluation() {
        #expect(CookieBannerMessage.evaluation(code: "(() => x.y)()").contains("catch (err) { return '0'; }"))
        #expect(
            CookieBannerMessage.evaluationResponse(id: "a'b", result: true)
                .contains(#"{type: 'evalResp', id: "a'b", result: true}"#))
    }

    @Test("The log names the page it is given and what was done, and stays quiet otherwise")
    func logging() {
        let done = CookieBannerMessage.done(cmp: "Sourcepoint", isCosmetic: false, milliseconds: 900, clicks: 3)
        #expect(
            done.logLine(page: "(private tab)")
                == "Cookie banner on (private tab): Sourcepoint rejected in 900 ms, 3 clicks")
        #expect(
            CookieBannerMessage.optOutResult(cmp: "X", succeeded: false).logLine(page: "https://a.test/")
                == "Cookie banner on https://a.test/: X could not be answered")
        #expect(CookieBannerMessage.optOutResult(cmp: "X", succeeded: true).logLine(page: "p") == nil)
        #expect(CookieBannerMessage.popupFound(cmp: "X").logLine(page: "p") == nil)
    }
}

/// The per-site switches share one shape with "Blocking on This Site": a site covers its subdomains, and each
/// list keeps to its own share of the defaults budget.
@Suite struct SiteListShareTests {
    @Test("Each new per-site list stops at its own share")
    func shares() throws {
        var banners = CookieBannerOffSites()
        var parameters = TrackingParameterSites()
        for index in 0..<300 {
            banners.set(true, for: URL(string: "https://site\(index).example.org/")!)
            parameters.set(true, for: URL(string: "https://site\(index).example.org/")!)
        }
        #expect(banners.hosts.count <= DefaultsBudget.cookieBannerOffSites.maxItems)
        #expect(try JSONEncoder().encode(banners.hosts).count <= DefaultsBudget.cookieBannerOffSites.maxBytes)
        #expect(parameters.hosts.count <= DefaultsBudget.trackingParameterSites.maxItems)
        #expect(banners.isOff(for: URL(string: "https://www.site299.example.org/a")))
    }
}
