import BrowserCore
import Foundation
import Testing

/// A rule from the lists can take out far more than its author meant on some page: on 2026-11-08 a
/// remove-node-text rule emptied 38 of a site's 65 inline scripts, its age dialog's among them,
/// and the page stayed blurred with nothing to press. The guard finds such a rule, and the TV asks
/// whether to turn it off on that site. It must not find the ordinary ones: a rule for a page
/// empties one or two scripts, and a hidden banner leaves the page scrollable.
@Suite struct AdvancedRuleGuardTests {
    private let rmnt = Scriptlet(name: "ubo-rmnt", args: ["script", "/x/"])

    @Test("A remove-node-text rule that empties more than 30% of the inline scripts is stopped; one script is fine")
    func emptiedScripts() {
        let broad = AdvancedRuleGuard.Report(inlineScripts: 65, emptiedScripts: [AdvancedRuleGuard.key(rmnt): 38])
        let verdicts = AdvancedRuleGuard.verdicts(broad)
        #expect(verdicts.map(\.key) == [AdvancedRuleGuard.key(rmnt)])
        #expect(verdicts.first?.reason == "remove-node-text emptied 38 of 65 inline scripts")
        let targeted = AdvancedRuleGuard.Report(inlineScripts: 65, emptiedScripts: [AdvancedRuleGuard.key(rmnt): 1])
        #expect(AdvancedRuleGuard.verdicts(targeted).isEmpty)
        // At the threshold itself the rule stays: 30 of 100 is not more than 30%.
        let edge = AdvancedRuleGuard.Report(inlineScripts: 100, emptiedScripts: [AdvancedRuleGuard.key(rmnt): 30])
        #expect(AdvancedRuleGuard.verdicts(edge).isEmpty)
    }

    @Test("A page with fewer than five inline scripts tells nothing, whatever the share")
    func fewScripts() {
        let small = AdvancedRuleGuard.Report(inlineScripts: 2, emptiedScripts: [AdvancedRuleGuard.key(rmnt): 2])
        #expect(AdvancedRuleGuard.verdicts(small).isEmpty)
    }

    @Test("A hidden element over most of the screen is stopped only when the page is left scroll-locked or blurred")
    func hiddenCover() {
        let rule = AdvancedRuleGuard.key(css: ".age-gate")
        let banner = AdvancedRuleGuard.key(css: ".ad-banner")
        let cover = [rule: 0.9, banner: 0.1]
        #expect(AdvancedRuleGuard.verdicts(.init(inlineScripts: 0, hiddenCover: cover)).isEmpty)
        let locked = AdvancedRuleGuard.verdicts(.init(inlineScripts: 0, hiddenCover: cover, scrollLocked: true))
        #expect(locked.map(\.key) == [rule])
        #expect(locked.first?.reason.contains("90%") == true)
        let blurred = AdvancedRuleGuard.verdicts(.init(inlineScripts: 0, hiddenCover: cover, blurred: true))
        #expect(blurred.map(\.key) == [rule])
        // A share of a viewport of no size: the percentage in the log line stopped the app.
        let endless = AdvancedRuleGuard.verdicts(.init(inlineScripts: 0, hiddenCover: [rule: .infinity], blurred: true))
        #expect(endless.map(\.key) == [rule])
    }

    @Test("Hiding rules are bare selectors or rules that set display: none; other styles are not watched")
    func hidingSelectors() {
        #expect(AdvancedRuleGuard.hidingSelector(".age-gate") == ".age-gate")
        #expect(AdvancedRuleGuard.hidingSelector(".age-gate { display: none !important; }") == ".age-gate")
        #expect(AdvancedRuleGuard.hidingSelector("body { overflow: auto !important; }") == nil)
        #expect(AdvancedRuleGuard.hidingSelector("  ") == nil)
    }

    @Test("The script's message becomes a report; anything else is ignored")
    func reportFromMessage() {
        let body: [String: Any] = [
            "inline": 10, "nodeText": [["key": "k", "emptied": 4]], "hidden": [["key": "c", "share": 0.75]],
            "locked": true, "blurred": false,
        ]
        #expect(
            AdvancedRuleGuard.Report(body: body)
                == .init(inlineScripts: 10, emptiedScripts: ["k": 4], hiddenCover: ["c": 0.75], scrollLocked: true))
        #expect(AdvancedRuleGuard.Report(body: "inline") == nil)
    }

    @Test("A stopped rule leaves that site's pages and its subdomains, and only that rule")
    func removingStoppedRules() {
        let other = Scriptlet(name: "set-constant", args: ["ads", "false"])
        let rules = AdvancedRules(css: [".age-gate", ".ad"], scriptlets: [rmnt, other])
        var stopped = DisabledAdvancedRules()
        stopped.add(AdvancedRuleGuard.key(rmnt), for: URL(string: "https://www.example.com/a"))
        stopped.add(AdvancedRuleGuard.key(css: ".age-gate"), for: URL(string: "https://example.com/"))
        let here = stopped.rules(for: URL(string: "https://video.example.com/watch"))
        let kept = AdvancedRuleGuard.removing(here, from: rules)
        #expect(kept.scriptlets == [other])
        #expect(kept.css == [".ad"])
        #expect(stopped.rules(for: URL(string: "https://example.org/")).isEmpty)
    }

    /// The page controls all the guard measures. The steered test page (docs/test-pages.md, row 36)
    /// locks its own scrolling once its screen-sized promo is hidden, and its report reads exactly
    /// like an age gate's that a rule took out (docs/bugs/2026-11-16-rule-guard-steered-by-page.md).
    @Test("A page that arranges to look broken gets the verdict a broken one gets: the report cannot tell")
    func arrangedLooksBroken() {
        let promo = AdvancedRuleGuard.key(css: ".wb-promo { display: none !important; }")
        let arranged = AdvancedRuleGuard.Report(inlineScripts: 3, hiddenCover: [promo: 1], scrollLocked: true)
        #expect(AdvancedRuleGuard.verdicts(arranged).map(\.key) == [promo])
    }

    /// A verdict can be arranged, so the guard turns nothing off by itself: it asks, for the
    /// page's site, and says what the rules did (owner, 2026-11-21).
    @Test("A verdict becomes a question about the page's site, with what its rules did")
    func question() throws {
        let gate = AdvancedRuleGuard.key(css: ".age-gate")
        let report = AdvancedRuleGuard.Report(
            inlineScripts: 65, emptiedScripts: [AdvancedRuleGuard.key(rmnt): 38], hiddenCover: [gate: 1],
            blurred: true)
        let page = try #require(URL(string: "https://www.example.com/watch"))
        let question = try #require(
            AdvancedRuleGuard.question(
                for: AdvancedRuleGuard.verdicts(report), on: page, declined: AdvancedRuleGuard.Declines()))
        #expect(question.site == "example.com")
        #expect(question.page == page)
        #expect(Set(question.keys) == [AdvancedRuleGuard.key(rmnt), gate])
        #expect(question.kinds == [.emptiedScripts, .coveredScreen])
        #expect(AdvancedRuleGuard.question(for: [], on: page, declined: AdvancedRuleGuard.Declines()) == nil)
        #expect(
            AdvancedRuleGuard.question(
                for: AdvancedRuleGuard.verdicts(report), on: URL(string: "about:blank"),
                declined: AdvancedRuleGuard.Declines()) == nil)
    }

    /// Keep Blocking keeps the rule, and the page cannot raise the question again and again: its
    /// site, subdomains included, is not asked again in the run. Another site still is.
    @Test("A site answered Keep Blocking is not asked again in the run, its subdomains included")
    func declines() {
        let verdicts = AdvancedRuleGuard.verdicts(
            .init(inlineScripts: 0, hiddenCover: [AdvancedRuleGuard.key(css: ".promo"): 1], scrollLocked: true))
        var declined = AdvancedRuleGuard.Declines()
        declined.add(URL(string: "https://www.example.com/a"))
        #expect(
            AdvancedRuleGuard.question(for: verdicts, on: URL(string: "https://example.com/b"), declined: declined)
                == nil)
        #expect(
            AdvancedRuleGuard.question(for: verdicts, on: URL(string: "https://video.example.com/"), declined: declined)
                == nil)
        #expect(
            AdvancedRuleGuard.question(for: verdicts, on: URL(string: "https://example.org/"), declined: declined)
                != nil)
    }

    /// A question waits while something else is on screen, and a page may have reloaded and
    /// asked again meanwhile: once its site is answered, the waiting one is not asked.
    @Test("A waiting question is dropped once its site was answered, or keeps only the rules still on")
    func waitingQuestion() throws {
        let promo = AdvancedRuleGuard.key(css: ".promo")
        let banner = AdvancedRuleGuard.key(css: ".banner")
        let verdicts = AdvancedRuleGuard.verdicts(
            .init(inlineScripts: 0, hiddenCover: [promo: 1, banner: 0.8], scrollLocked: true))
        let page = URL(string: "https://example.com/")
        let question = try #require(
            AdvancedRuleGuard.question(for: verdicts, on: page, declined: AdvancedRuleGuard.Declines()))
        #expect(AdvancedRuleGuard.stillToAsk(question, declined: .init(), off: []) == question)
        var declined = AdvancedRuleGuard.Declines()
        declined.add(page)
        #expect(AdvancedRuleGuard.stillToAsk(question, declined: declined, off: []) == nil)
        let left = AdvancedRuleGuard.stillToAsk(question, declined: .init(), off: [AdvancedRuleGuard.digest(promo)])
        #expect(left?.keys == [banner])
        #expect(
            AdvancedRuleGuard.stillToAsk(
                question, declined: .init(), off: [AdvancedRuleGuard.digest(promo), AdvancedRuleGuard.digest(banner)])
                == nil)
    }

    /// A yes is the user's own choice, kept with the site's other choices: it must survive the
    /// app's run and fit its share of the defaults.
    @Test("The rules the user turned off are stored within their share, newest kept, and read back")
    func storedAnswers() throws {
        var off = DisabledAdvancedRules()
        for n in 0..<500 { off.add("rule \(n)", for: URL(string: "https://site\(n).example/")) }
        #expect(off.entries.count <= DefaultsBudget.disabledAdvancedRules.maxItems)
        let data = try JSONEncoder().encode(off)
        #expect(try JSONEncoder().encode(off.entries).count <= DefaultsBudget.disabledAdvancedRules.maxBytes)
        #expect(off.entries.first?.site == "site499.example")
        #expect(try JSONDecoder().decode(DisabledAdvancedRules.self, from: data) == off)
    }

    @Test("Reset This Site takes back the rules turned off for the site and its parent, not another site's")
    func resetSite() {
        var off = DisabledAdvancedRules()
        off.add("parent", for: URL(string: "https://example.com/"))
        off.add("child", for: URL(string: "https://video.example.com/"))
        off.add("other", for: URL(string: "https://example.org/"))
        off.removeAll(covering: URL(string: "https://video.example.com/watch"))
        #expect(off.rules(for: URL(string: "https://video.example.com/")).isEmpty)
        #expect(off.rules(for: URL(string: "https://example.org/")) == [AdvancedRuleGuard.digest("other")])
    }

    @Test("The check is added only for pages with a rule it watches: remove-node-text on scripts, or plain hiding")
    func scriptOnlyWhenNeeded() throws {
        #expect(
            AdvancedRuleGuard.script(
                for: AdvancedRules(scriptlets: [Scriptlet(name: "set-constant", args: ["a", "1"])])) == nil)
        #expect(AdvancedRuleGuard.script(for: AdvancedRules(css: ["body { overflow: auto !important; }"])) == nil)
        let script = try #require(AdvancedRuleGuard.script(for: AdvancedRules(css: [".age-gate"], scriptlets: [rmnt])))
        #expect(script.contains(AdvancedRuleGuard.messageName))
        #expect(script.contains("\"selector\":\".age-gate\""))
        #expect(script.contains("\"pattern\":\"\\/x\\/\""))
    }
}
