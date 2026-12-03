import BrowserCore
import Foundation
import Testing

/// While a main-frame load waits, WebKit's `url` already names the address being loaded, and the old
/// page stays on screen. A page can start a load that never answers and so borrow the name and the
/// choices of any site: the advanced-rule guard asked "A block list rule may be breaking b.example"
/// over a page of a.example and kept the answer for b.example, and This Site > Pop-ups and Autoplay
/// read b.example's choices for a.example's own windows and media
/// (docs/bugs/2026-12-03-rule-guard-names-pending-site.md).
@Suite struct ShownPageTests {
    private let pageA = URL(string: "https://www.a.example/news?id=1")!
    private let pageB = URL(string: "https://b.example:81/")!

    @Test("A document is on screen when it, the committed page and the load waiting are one site")
    func documentOnScreen() {
        let settled = ShownPage(committed: pageA, loading: pageA)
        #expect(settled.shows(pageA))
        // The same document after `history.pushState`: WebKit's url moved within the site.
        let pushed = ShownPage(committed: pageA, loading: URL(string: "https://a.example/news?id=2")!)
        #expect(pushed.shows(URL(string: "https://a.example/news?id=2")))
    }

    @Test("A report from the page on screen is not taken while it waits for a load of another site")
    func pendingLoadOfAnotherSite() {
        // The bug: the report named nothing and was paired with `loading`, b.example.
        let leaving = ShownPage(committed: pageA, loading: pageB)
        #expect(!leaving.shows(pageA))
        #expect(!leaving.shows(pageB))
    }

    @Test("A report from a page that has gone is not taken for the one that came after it")
    func reportFromAnOldDocument() {
        let arrived = ShownPage(committed: pageB, loading: pageB)
        #expect(!arrived.shows(pageA))
        #expect(!ShownPage(committed: nil, loading: pageA).shows(pageA))
        #expect(!arrived.shows(nil))
    }

    @Test("A choice that lets the page do more holds only where both sites have it")
    func choiceForBoth() {
        let allowed: Set<String> = ["b.example"]
        func allows(_ url: URL?) -> Bool { BlockingOffSites.site(of: url).map(allowed.contains) ?? false }
        // a.example has no Allow; the load of b.example, whose Allow it is, does not lend it.
        #expect(!ShownPage(committed: pageA, loading: pageB).allows(allows))
        // b.example's own page, with nothing waiting, keeps it.
        #expect(ShownPage(committed: pageB, loading: pageB).allows(allows))
        // A page of b.example that starts a load of a.example loses it until it is back.
        #expect(!ShownPage(committed: pageB, loading: pageA).allows(allows))
        // A web view with no address waits for nothing.
        #expect(ShownPage(committed: pageB, loading: nil).allows(allows))
    }

    @Test("The guard's report carries the address its document read for itself")
    func guardReportNamesItsDocument() throws {
        let body: [String: Any] = ["page": pageA.absoluteString, "inline": 10]
        #expect(AdvancedRuleGuard.Report(body: body)?.page == pageA)
        let rules = AdvancedRules(scriptlets: [Scriptlet(name: "ubo-rmnt", args: ["script", "/x/"])])
        let script = try #require(AdvancedRuleGuard.script(for: rules))
        #expect(script.contains("page: location.href"))
    }
}
