import Foundation
import Testing

@testable import BrowserCore

/// A page a block list stopped must say so, and say which list, or the viewer sees "Can't Open the
/// Page" with a Reload that is blocked again (C25). WebKit names the compiled group that blocked
/// the address, never the list inside it, so the names come from the group's lists; an
/// exception-only list such as uBlock Unbreak blocks nothing and must never be named.
@Suite struct BlockedPageTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    private let lists = [
        Blocklist(
            id: "ublock-badware", title: "uBlock filters – Badware risks", url: URL(string: "https://b.test/1")!,
            kind: .malware),
        Blocklist(id: "easyprivacy", title: "EasyPrivacy", url: URL(string: "https://b.test/2")!, kind: .privacy),
        Blocklist(
            id: "plowe-0", title: "Peter Lowe’s Ad and tracking server list", url: URL(string: "https://b.test/3")!,
            kind: .privacy),
        Blocklist(
            id: "ublock-unbreak", title: "uBlock filters – Unbreak", url: URL(string: "https://b.test/4")!, kind: .ads,
            isExceptionList: true),
    ]

    private var compiled: [PageBlocker.Compiled] {
        [
            .init(
                identifier: "wb-blocklist-badware-0123456789abcdef", group: "badware",
                listIDs: ["ublock-badware", "ublock-unbreak"]),
            .init(
                identifier: "wb-blocklist-privacy-0123456789abcdef", group: "privacy",
                listIDs: ["easyprivacy", "plowe-0", "ublock-unbreak"]),
            .init(identifier: "wb-blocklist-mine-0123456789abcdef", group: "mine", listIDs: ["mine-0123456789abcdef"]),
        ]
    }

    @Test("WebKit's error 104 is a blocked page, with what stopped it kept; no other error carries a blocker")
    func blockedReason() {
        #expect(PageFailure.reason(domain: "WebKitErrorDomain", code: 104) == .blocked)
        #expect(PageFailure.reason(domain: NSURLErrorDomain, code: 104) != .blocked)
        let blocker = PageBlocker(groups: [.init(name: "badware", lists: ["x"])])
        let failure = PageFailure(
            domain: "WebKitErrorDomain", code: 104, address: url("https://bad.example/"), blocker: blocker)
        #expect(failure.blocker == blocker)
        let other = PageFailure(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, address: nil, blocker: blocker)
        #expect(other.blocker == nil)
        // A blocked page WebKit did not report still is one, named by nothing.
        #expect(PageFailure(reason: .blocked, address: nil).blocker?.isUnknown == true)
    }

    @Test("A group of one blocking list names that list, and Unbreak is never named")
    func oneList() {
        let blocker = PageBlocker.named(
            reported: ["wb-blocklist-badware-0123456789abcdef"], compiled: compiled, lists: lists)
        #expect(blocker.groups == [.init(name: "badware", lists: ["uBlock filters – Badware risks"])])
        #expect(!blocker.byMyFilters)
    }

    @Test("A group of several lists names them all: WebKit cannot say which one matched")
    func severalLists() {
        let blocker = PageBlocker.named(
            reported: ["wb-blocklist-privacy-0123456789abcdef"], compiled: compiled, lists: lists)
        #expect(blocker.groups.first?.lists == ["EasyPrivacy", "Peter Lowe’s Ad and tracking server list"])
    }

    @Test("Two groups that both blocked are both named, each once, in WebKit's order")
    func twoGroups() {
        let blocker = PageBlocker.named(
            reported: [
                "wb-blocklist-mine-0123456789abcdef", "wb-blocklist-privacy-0123456789abcdef",
                "wb-blocklist-mine-0123456789abcdef",
            ], compiled: compiled, lists: lists)
        #expect(blocker.groups.map(\.name) == ["mine", "privacy"])
        #expect(blocker.byMyFilters)
        #expect(blocker.groups.first?.lists == [], "My Filters is the owner's rules, not a list with a title")
    }

    @Test("The list a previous run compiled, still attached, is named by its group")
    func previousRunsList() {
        let blocker = PageBlocker.named(
            reported: ["wb-blocklist-hosts-fedcba9876543210"], compiled: compiled, lists: lists)
        #expect(blocker.groups == [.init(name: "hosts", lists: [])])
    }

    @Test(
        "An extension's network rules are named as the extension, and Allow This Website is not offered for them alone")
    func extensions() {
        let name: (String) -> String? = { $0.hasPrefix("wb-extension-") ? "WB Extras" : nil }
        let only = PageBlocker.named(
            reported: ["wb-extension-abc-0123456789abcdef"], compiled: compiled, lists: lists, extensionName: name)
        #expect(only.extensions == ["WB Extras"])
        #expect(!only.canAllow, "the site's blocking switch does not reach an extension's rules")
        let both = PageBlocker.named(
            reported: ["wb-extension-abc-0123456789abcdef", "wb-blocklist-badware-0123456789abcdef"],
            compiled: compiled,
            lists: lists, extensionName: name)
        #expect(both.canAllow)
        // An identifier of someone else's is not ours to name.
        #expect(PageBlocker.named(reported: ["other-list"], compiled: compiled, lists: lists).isUnknown)
        #expect(PageBlocker().canAllow, "a block nothing named was most likely a list's")
    }

    @Test("Allow This Website is for the blocked address's site, not the page the tab showed")
    func siteToAllow() {
        let blocked = PageFailure(
            reason: .blocked, address: url("https://www.ads.example/landing?id=1"),
            blocker: PageBlocker(groups: [.init(name: "privacy", lists: [])]))
        #expect(blocked.siteToAllow == "ads.example")
        let byExtension = PageFailure(
            reason: .blocked, address: url("https://ads.example/"), blocker: PageBlocker(extensions: ["WB Extras"]))
        #expect(byExtension.siteToAllow == nil)
        #expect(PageFailure(reason: .timedOut, address: url("https://ads.example/")).siteToAllow == nil)
    }

    @Test("The site Allow This Website names is the one the existing switch turns off, subdomains included")
    func allowChangesTheSwitch() throws {
        let blocked = url("https://www.ads.example/landing")
        let site = try #require(PageFailure(reason: .blocked, address: blocked).siteToAllow)
        var saved = BlockingOffSites()
        saved.set(true, for: blocked)
        #expect(saved.hosts == [site])
        #expect(saved.isOff(for: url("https://cdn.ads.example/x")))
        #expect(!saved.isOff(for: url("https://news.example/")))
    }

    @Test("In a private tab the allowance is for private tabs only and leaves the saved list untouched")
    func privateAllowance() {
        let blocked = url("https://ads.example/landing")
        let saved = BlockingOffSites()
        var choices = PrivateSiteChoices()
        choices.set(.blocking, off: true, for: blocked)
        #expect(choices.isOff(.blocking, for: blocked, saved: saved, isPrivate: true))
        #expect(!choices.isOff(.blocking, for: blocked, saved: saved, isPrivate: false))
        #expect(saved.hosts.isEmpty)
        choices.end()
        #expect(
            !choices.isOff(.blocking, for: blocked, saved: saved, isPrivate: true), "it ends with the last private tab")
    }
}

/// The main document's report comes before its failure, among the reports of the page's other
/// loads, so the failure finds it by address; a report for another address must never name the
/// list that stopped this one.
@Suite struct BlockReportsTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test("The lists that reported an address are found by it, each once, in order")
    func byAddress() {
        var reports = BlockReports()
        reports.record(url: url("https://t.test/p.gif"), list: "privacy")
        reports.record(url: url("https://bad.example/"), list: "badware")
        reports.record(url: url("https://bad.example/"), list: "hosts")
        reports.record(url: url("https://bad.example/"), list: "badware")
        #expect(reports.lists(for: url("https://bad.example/")) == ["badware", "hosts"])
        #expect(
            reports.lists(for: url("https://bad.example/#top")) == ["badware", "hosts"], "a fragment is never requested"
        )
        #expect(reports.lists(for: url("https://other.example/")).isEmpty)
        #expect(reports.lists(for: nil).isEmpty)
    }

    @Test("Only the last few loads are kept, so a busy page cannot grow it")
    func bounded() {
        var reports = BlockReports()
        for index in 0..<(BlockReports.kept + 5) { reports.record(url: url("https://t.test/\(index)"), list: "ads") }
        #expect(reports.lists(for: url("https://t.test/0")).isEmpty)
        #expect(reports.lists(for: url("https://t.test/\(BlockReports.kept + 4)")) == ["ads"])
        reports.reset()
        #expect(reports.lists(for: url("https://t.test/\(BlockReports.kept + 4)")).isEmpty)
    }
}

/// Naming the owner's rule means reading WebKit's JSON as WebKit does for a main document. A rule
/// that only applies to scripts, to third-party loads or to other sites did not stop the page, and
/// an exception after a block undoes it.
@Suite struct ContentRuleMatchTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    private func json(_ rules: [[String: Any]]) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: rules), encoding: .utf8)!
    }

    private func block(_ trigger: [String: Any]) -> [String: Any] { ["trigger": trigger, "action": ["type": "block"]] }

    @Test("A block whose filter matches the address blocks it; case is ignored unless the rule asks")
    func filter() {
        let page = url("https://ads.example/Landing")
        #expect(
            ContentRuleMatch.blocksMainDocument(json: json([block(["url-filter": "ads\\.example/landing"])]), url: page)
        )
        #expect(
            !ContentRuleMatch.blocksMainDocument(
                json: json([block(["url-filter": "landing", "url-filter-is-case-sensitive": true])]), url: page))
        #expect(!ContentRuleMatch.blocksMainDocument(json: json([block(["url-filter": "other"])]), url: page))
    }

    @Test("A rule for other resource types, third-party loads or child frames does not stop a page")
    func mainDocumentOnly() {
        let page = url("https://ads.example/")
        for trigger: [String: Any] in [
            ["url-filter": ".*", "resource-type": ["script"]],
            ["url-filter": ".*", "load-type": ["third-party"]],
            ["url-filter": ".*", "load-context": ["child-frame"]],
        ] {
            #expect(!ContentRuleMatch.blocksMainDocument(json: json([block(trigger)]), url: page), "\(trigger)")
        }
        #expect(
            ContentRuleMatch.blocksMainDocument(
                json: json([block(["url-filter": ".*", "resource-type": ["document"], "load-type": ["first-party"]])]),
                url: page))
    }

    @Test("if-domain and unless-domain read the page's host, a star taking its subdomains")
    func domains() {
        let page = url("https://news.ads.example/")
        #expect(
            ContentRuleMatch.blocksMainDocument(
                json: json([block(["url-filter": ".*", "if-domain": ["*ads.example"]])]), url: page))
        #expect(
            !ContentRuleMatch.blocksMainDocument(
                json: json([block(["url-filter": ".*", "if-domain": ["ads.example"]])]), url: page))
        #expect(
            !ContentRuleMatch.blocksMainDocument(
                json: json([block(["url-filter": ".*", "unless-domain": ["*ads.example"]])]), url: page))
    }

    @Test("A later ignore-previous-rules undoes the block, and a block after it blocks again")
    func order() {
        let page = url("https://ads.example/")
        let allow: [String: Any] = ["trigger": ["url-filter": "ads"], "action": ["type": "ignore-previous-rules"]]
        let any = block(["url-filter": ".*"])
        #expect(!ContentRuleMatch.blocksMainDocument(json: json([any, allow]), url: page))
        #expect(ContentRuleMatch.blocksMainDocument(json: json([any, allow, any]), url: page))
    }

    @Test("A trigger with a field this does not read is not taken to block, so no rule is named wrongly")
    func unknownField() {
        #expect(
            !ContentRuleMatch.blocksMainDocument(
                json: json([block(["url-filter": ".*", "if-something-new": ["x"]])]), url: url("https://ads.example/")))
        #expect(!ContentRuleMatch.blocksMainDocument(json: "not json", url: url("https://ads.example/")))
    }
}
