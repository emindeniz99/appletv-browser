import BrowserCore
import Foundation
import Testing

/// Cookie banners are answered by autoconsent running in every frame. Each frame must get the rules that can
/// apply to it, and only those: a site rule that never reaches its site leaves the banner up, and the whole
/// 600 KB set in every frame would cost the TV on every page. The choice must be autoconsent's own.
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

    @Test("No frame rule hides anything: the app's sheets reach the top document alone")
    func frameRulesDoNotHide() throws {
        // A cosmetic rule's `hide` and `stylesheet` steps become a sheet in the top document
        // (`CookieBannerSheets`), which cannot reach one subframe, so the app drops them from a
        // subframe. A rule update that adds one to a frame rule must be looked at.
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/Autoconsent/compact-rules.json")
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let rules = try #require(root["r"] as? [[Any]])
        let index = try #require(root["index"] as? [String: Any])
        let frames = try #require(index["frameRuleRange"] as? [Int])
        func hides(_ steps: Any?) -> Bool {
            switch steps {
            case let list as [Any]: list.contains(where: hides)
            case let step as [String: Any]:
                step["h"] != nil || step["stylesheet"] != nil || step.values.contains(where: hides)
            default: false
            }
        }
        // A rule's steps are its slots 6 to 9: detect CMP, detect popup, opt out, test.
        let hiding = rules[frames[0]..<frames[1]].filter { hides(Array($0.dropFirst(6).prefix(4))) }
            .compactMap { $0[1] as? String }
        // Enough frame rules that the check means something: 34 in 17.2.0, 16 in 18.13.0, which merged
        // the generated per-site ones into named rules (docs/audits/2026-12-04-autoconsent-18.13.0.md).
        #expect(frames[1] - frames[0] > 10)
        #expect(hiding == [])
    }
}

/// Some rules "reject" a notice that offers no choice by pressing its only button (OK, close, a lone accept), which
/// acknowledges it and on some sites stores consent (docs/audits/2026-12-04-autoconsent-18.13.0.md, finding 2). Reject,
/// the default, must disable them; Reject or Dismiss must let them run. The list is generated from rules.json, which
/// the app does not ship, so it must belong to the compact set the app does ship.
@Suite struct CookieBannerNoticesTests {
    private let vendored = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../Browser/Resources/Autoconsent/compact-rules.json")

    /// The `disabledCmps` of an init answer.
    private func disabled(_ mode: CookieBannerMode) throws -> [String] {
        let rules = #"{"v":1,"s":[],"r":[]}"#
        let script = CookieBannerMessage.initResponse(rulesJSON: rules, isMainFrame: true, mode: mode)
        let start = try #require(script.range(of: "config: ")).upperBound
        let end = try #require(script.range(of: ", rules: ")).lowerBound
        let config = try #require(
            try JSONSerialization.jsonObject(with: Data(script[start..<end].utf8)) as? [String: Any])
        return try #require(config["disabledCmps"] as? [String])
    }

    @Test("Reject disables the rules that press a notice's only button; Reject or Dismiss runs them")
    func disabledRules() throws {
        // cookie-disclaimer-close is generic, so it runs on every site: it presses a close button that
        // carries the banner's accept class (finding 3). Kaggle's "Got it" and Bing's notice are site rules.
        for name in ["cookie-disclaimer-close", "kaggle", "bing.com-notice"] {
            #expect(try disabled(.reject).contains(name))
            #expect(try !disabled(.rejectOrDismiss).contains(name))
        }
        #expect(try disabled(.rejectOrDismiss) == [])
        #expect(CookieBannerMode.default == .reject)
    }

    @Test("A rule that presses a real reject button stays on in both modes")
    func refusalsStay() throws {
        // Their opt-outs press Reject all and Deny, their opt-ins Accept all and Allow. A list that took
        // them would leave their banners up for nothing.
        for name in ["uk-parliament", "webflow"] {
            #expect(try !disabled(.reject).contains(name))
        }
    }

    @Test("The list was generated from the compact set the app ships, and names only rules in it")
    func generatedFromTheVendoredRules() throws {
        // An autoconsent update that copies new rules without running scripts/vendor/autoconsent_notices.py
        // fails here (Browser/Resources/Autoconsent/README.md).
        let data = try Data(contentsOf: vendored)
        #expect(
            RuleListIdentifier.sha256(data) == CookieBannerNotices.compactRulesSHA256,
            "run python3 -I scripts/vendor/autoconsent_notices.py <package> after copying the rules")
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let names = Set(try #require(root["r"] as? [[Any]]).compactMap { $0[1] as? String })
        #expect(Set(CookieBannerNotices.names).subtracting(names) == [])
        #expect(CookieBannerNotices.names.count > 100)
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
        #expect(
            CookieBannerMessage(body: ["type": "wbPrehide", "css": "#a { opacity: 0 }"])
                == .prehide(css: "#a { opacity: 0 }"))
        #expect(CookieBannerMessage(body: ["type": "wbPrehide"]) == nil)
        #expect(CookieBannerMessage(body: ["type": "wbUndoPrehide"]) == .endPrehide)
        #expect(
            CookieBannerMessage(body: ["type": "wbHide", "css": "#b { display: none }"])
                == .hide(css: "#b { display: none }"))
        #expect(
            CookieBannerMessage(body: ["type": "wbStylesheet", "css": "body { overflow: auto }", "key": "unlock"])
                == .stylesheet(css: "body { overflow: auto }", key: "unlock"))
        #expect(
            CookieBannerMessage(body: ["type": "wbStylesheet", "css": "a {}"]) == .stylesheet(css: "a {}", key: nil))
        #expect(CookieBannerMessage(body: ["type": "wbHide", "css": ""]) == nil)
        #expect(CookieBannerMessage(body: ["type": "wbUnhideAll"]) == .unhideAll)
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
        let script = CookieBannerMessage.initResponse(
            rulesJSON: #"{"v":1,"s":[],"r":[]}"#, isMainFrame: true, mode: .default)
        #expect(script.contains("type: 'initResp'"))
        #expect(script.contains(#""autoAction":"optOut""#))
        #expect(script.contains(#""heuristicMode":"reject""#))
        #expect(script.contains(#""detectMultipleCmps":true"#))
        #expect(script.contains(#"compact: {"v":1,"s":[],"r":[]}"#))
    }

    @Test("Only a main frame prehides: the app's sheet reaches the top document alone")
    func prehideOnlyInTheMainFrame() {
        // A sheet that could reach a subframe would reach every frame of the page, with that
        // frame's selectors; so a subframe does not prehide at all (docs/engine.md, Cookie banners).
        let rules = #"{"v":1,"s":[],"r":[]}"#
        let main = CookieBannerMessage.initResponse(rulesJSON: rules, isMainFrame: true, mode: .default)
        let frame = CookieBannerMessage.initResponse(rulesJSON: rules, isMainFrame: false, mode: .default)
        #expect(main.contains(#""enablePrehide":true"#))
        #expect(frame.contains(#""enablePrehide":false"#))
    }

    @Test("The vendored bundle hides through the app, with no style element in the page")
    func vendoredBundleHidesThroughTheApp() throws {
        // As published, the bundle hides in `style#autoconsent-prehide` and
        // `style#autoconsent-css-rules`, elements of the page that tell any page watching its DOM
        // that the setting is on, and which consent manager matched. The local change (README.md
        // beside it) sends the CSS to the app instead; an update that drops it, or a new caller of
        // `getStyleElement`, must fail here.
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/Autoconsent/autoconsent.playwright.js")
        let bundle = try String(contentsOf: file, encoding: .utf8)
        #expect(bundle.components(separatedBy: "getStyleElement(").count == 2, "only its definition")
        for message in [
            #"sendContentMessage({ type: "wbPrehide", css:"#, #"sendContentMessage({ type: "wbUndoPrehide" })"#,
            #"sendContentMessage({ type: "wbHide", css:"#, #"sendContentMessage({ type: "wbStylesheet", css:"#,
            #"sendContentMessage({ type: "wbUnhideAll" })"#,
        ] {
            #expect(bundle.contains(message))
        }
        // The prehide is one rule for every generic rule's selectors. 18.13.0 brought a selector
        // WebKit cannot parse (a `:has()` inside a `:has()`), which dropped that whole rule: no
        // banner was prehidden on any page. In `:is()`, a forgiving list, it drops only itself.
        for kind in ["wbPrehide", "wbHide"] {
            #expect(bundle.contains(#"sendContentMessage({ type: "\#(kind)", css: `:is(${selector}) {"#))
        }
    }

    @Test("The prehide is one rule for each selector, not one list tried on every element")
    func prehideRules() {
        // docs/bugs/2026-12-24-cookie-prehide-rule-keeps-the-page-busy.md.
        func prehide(_ css: String) -> String? {
            guard case .prehide(let css) = CookieBannerMessage(body: ["type": "wbPrehide", "css": css]) else {
                return nil
            }
            return css
        }
        #expect(prehide(":is(#a,.b > c) { opacity: 0 } ") == "#a{ opacity: 0 } \n.b > c{ opacity: 0 } ")
        // Commas and brackets that are part of a selector: a list in `:is()` or `:not()`, a string,
        // an escape.
        #expect(
            prehide(#":is(.a:not(.b, .c),[d="),]"],.e\,f,.g\)h:has(a[href*='x'])) {x:y}"#)
                == #".a:not(.b, .c){x:y}"# + "\n" + #"[d="),]"]{x:y}"# + "\n" + #".e\,f{x:y}"# + "\n"
                + #".g\)h:has(a[href*='x']){x:y}"#)
        // Any other form stays as it is: a rule that only starts with the list, or no whole rule.
        for css in [":is(#a, .b) > c {x:y}", ":is(#a, .b", ".a, .b {x:y}"] { #expect(prehide(css) == css) }
    }

    @Test("Every selector of the vendored prehide gets its own rule, none lost or cut")
    func vendoredPrehideRules() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/Autoconsent/compact-rules.json")
        let rules = try #require(CookieBannerRules(json: Data(contentsOf: file)))
        let json = Data(rules.rulesJSON(url: "https://a.test/", isMainFrame: true).utf8)
        let generic = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        let strings = try #require(generic["s"] as? [String])
        let selectors = try #require(generic["r"] as? [[Any]]).flatMap { rule in
            (rule[5] as? [Int] ?? []).map { strings[$0] }
        }
        #expect(selectors.count > 900)
        let list = selectors.joined(separator: ",")
        let css = CookieBannerPrehide.ruleForEachSelector(":is(\(list)) {}")
        #expect(css.components(separatedBy: "{}\n").joined(separator: ",") == list + "{}")
        // Each rule is whole: its brackets close, those in a string aside.
        for rule in css.replacing(/"[^"]*"|'[^']*'/, with: "").components(separatedBy: "\n") {
            for (open, close) in [("(", ")"), ("[", "]")] {
                #expect(
                    rule.components(separatedBy: open).count == rule.components(separatedBy: close).count, "\(rule)")
            }
        }
    }

    @Test("The page's text is not scanned for a report nobody reads")
    func noTextScan() throws {
        // `enableHeuristicDetection` reads the whole page's `innerText` at every attempt to find a
        // banner, up to 21 times, for two fields of the `report` message. The app drops that message;
        // should it ever read it, or the bundle use the fields for more, this must be decided again.
        let script = CookieBannerMessage.initResponse(
            rulesJSON: #"{"v":1,"s":[],"r":[]}"#, isMainFrame: true, mode: .default)
        #expect(script.contains(#""enableHeuristicDetection":false"#))
        guard case .other = CookieBannerMessage(body: ["type": "report", "state": ["heuristicPatterns": ["x"]]]) else {
            Issue.record("the app reads autoconsent's report")
            return
        }
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/Autoconsent/autoconsent.playwright.js")
        let bundle = try String(contentsOf: file, encoding: .utf8)
        #expect(bundle.components(separatedBy: "enableHeuristicDetection").count == 3, "its default and the scan")
        #expect(bundle.components(separatedBy: "state.heuristicPatterns").count == 3, "the scan's own comparison")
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

/// What the answerer hides goes into sheets bound to the web view, which go into the document open when they
/// are added. The prehide must end when autoconsent says and never outlive its page: a sheet left in a page
/// that goes into the back-forward cache comes back with it, and nothing takes it out then. The hiding of a
/// cosmetic rule must last the page's life, the back-forward cache included, and no longer.
@Suite struct CookieBannerSheetsTests {
    private let page = URL(string: "https://news.test/story")!

    @Test("Autoconsent's end takes out every sheet of the prehide, and only once")
    func end() {
        var sheets = CookieBannerSheets<Int>()
        sheets.addPrehide(1)
        sheets.addPrehide(2)
        #expect(sheets.endPrehide() == [1, 2])
        #expect(sheets.endPrehide() == [])
    }

    @Test("Leaving the page takes its prehide out, and a late prehide of it is dropped until the next commits")
    func leaving() {
        var sheets = CookieBannerSheets<Int>()
        sheets.addPrehide(1)
        #expect(sheets.willLoad(URL(string: "https://other.test/"), from: page) == [1])
        // The old page's prehide, still on its way: it would land in the old document as it goes
        // into the cache, or in the next page.
        #expect(!sheets.acceptsPrehide)
        #expect(sheets.didCommit() == [])
        #expect(sheets.acceptsPrehide)
        sheets.addPrehide(2)
        #expect(sheets.didCommit() == [2])
    }

    @Test("A move to a fragment keeps the document and its prehide; a reload or another page does not")
    func sameDocument() {
        var sheets = CookieBannerSheets<Int>()
        sheets.addPrehide(1)
        #expect(sheets.willLoad(URL(string: "https://news.test/story#comments"), from: page) == [])
        #expect(sheets.acceptsPrehide)
        // A reload is a new document.
        #expect(sheets.willLoad(page, from: page) == [1])
        var other = CookieBannerSheets<Int>()
        other.addPrehide(1)
        #expect(other.willLoad(URL(string: "https://news.test/other#a"), from: page) == [1])
    }

    @Test("A cosmetic rule's hiding stays while the page is left, for the cache, and goes at the next commit")
    func hidingLastsThePage() {
        var sheets = CookieBannerSheets<Int>()
        #expect(sheets.takesHiding(key: "#banner") == true)
        sheets.addHiding(1)
        sheets.addPrehide(2)
        // The end of the prehide is not the end of the hiding.
        #expect(sheets.endPrehide() == [2])
        #expect(sheets.willLoad(URL(string: "https://other.test/"), from: page) == [])
        #expect(sheets.didCommit() == [1])
        // The next document starts afresh: the same rule goes in again there.
        #expect(sheets.takesHiding(key: "#banner") == true)
    }

    @Test("A hiding rule goes in once per document, and autoconsent's undo takes them all out")
    func hidingOnce() {
        var sheets = CookieBannerSheets<Int>()
        #expect(sheets.takesHiding(key: "unlock") == true)
        sheets.addHiding(1)
        #expect(sheets.takesHiding(key: "unlock") == false)
        #expect(sheets.takesHiding(key: "#other") == true)
        sheets.addHiding(2)
        #expect(sheets.endHiding() == [1, 2])
        #expect(sheets.takesHiding(key: "unlock") == true)
    }

    @Test("Each sheet has an address of its own, as WebKit takes a sheet out of a document by its address")
    func addresses() {
        var sheets = CookieBannerSheets<Int>()
        let first = sheets.nextBaseURL()
        #expect(first != nil)
        #expect(first != sheets.nextBaseURL())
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
