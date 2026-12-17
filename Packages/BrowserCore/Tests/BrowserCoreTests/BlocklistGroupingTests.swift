import BrowserCore
import Foundation
import Testing

/// WebKit compiles each content rule list on its own, refuses one past 150,000 rules, and applies a list's
/// exceptions only inside that list. Packed wrongly, either a compile fails and a whole group stops blocking,
/// or uBlock's fixes stop reaching the EasyList rules they exist to fix and ordinary sites break.
@Suite struct BlocklistGroupingTests {
    private func list(_ id: String, _ kind: BlocklistKind, exceptions: Bool = false) -> Blocklist {
        Blocklist(
            id: id, title: id, url: URL(string: "https://lists.test/\(id).txt")!, kind: kind,
            isExceptionList: exceptions)
    }

    @Test("The default lists make the owner's six groups, each carrying uBlock's Unbreak exceptions")
    func defaultGroups() {
        let groups = BlocklistGrouping.groups(for: BlocklistCatalog.defaults.map { ($0, Self.measured[$0.id] ?? 0) })
        #expect(groups.map(\.name) == ["ads", "privacy", "privacy-2", "badware", "annoyances", "hosts"])
        #expect(
            groups[0].listIDs == [
                "ublock-filters", "ublock-quick-fixes", "easylist", "adguard-13", "adguard-11", "adguard-2",
                "ublock-unbreak",
            ])
        #expect(groups[1].listIDs == ["easyprivacy", "ublock-privacy", "plowe-0", "ublock-unbreak"])
        #expect(groups[2].listIDs == ["adguard-3", "ublock-unbreak"])
        // Block Malware & Phishing Sites' three lists, one group: 72,573 rules on 2026-12-17.
        #expect(groups[3].listIDs == ["ublock-badware", "urlhaus-1", "curben-phishing", "ublock-unbreak"])
        #expect(groups[4].listIDs == ["adguard-4", "fanboy-cookiemonster", "ublock-unbreak"])
        // The DNS filter, pruned to fit, after the groups it is pruned against.
        #expect(groups[5].listIDs == ["adguard-15", "ublock-unbreak"])
        #expect(groups.allSatisfy { $0.listIDs.last == "ublock-unbreak" && !$0.isOverLimit })
        #expect(groups[0].estimatedRules == 10_915 + 175 + 60_045 + 3_816 + 4_954 + 39_349 + 1_443)
    }

    /// Each default list's rules after conversion on its own (build of 2026-11-07); the DNS filter's
    /// after pruning.
    private static let measured: [String: Int] = [
        "ublock-filters": 10_915, "ublock-quick-fixes": 175, "ublock-unbreak": 1_443, "easylist": 60_045,
        "adguard-13": 3_816, "easyprivacy": 56_479, "ublock-privacy": 984, "plowe-0": 3_559,
        "ublock-badware": 4_767, "adguard-11": 4_954, "adguard-2": 39_349, "adguard-3": 113_126, "adguard-4": 8_526,
        "fanboy-cookiemonster": 9_710, "adguard-15": 32_498,
        // 2026-12-17.
        "urlhaus-1": 2_162, "curben-phishing": 64_337,
    ]

    /// AdGuard Base's exceptions fix its own rules and, as AdGuard's apps compile them, the ad lists
    /// beside it; Tracking Protection's fix Tracking Protection's. Neither list may be split from its
    /// exceptions, and Base must share the ad group so uBlock's and EasyList's exceptions reach it too.
    @Test("AdGuard Base joins the ad lists; Tracking Protection, too big to join EasyPrivacy, gets a group")
    func adGuardListsKeepTheirExceptions() {
        let groups = BlocklistGrouping.groups(for: BlocklistCatalog.defaults.map { ($0, Self.measured[$0.id] ?? 0) })
        let base = groups.filter { $0.listIDs.contains("adguard-2") }
        #expect(base.map(\.name) == ["ads"])
        #expect(base.first?.listIDs.contains("easylist") == true)
        let tracking = groups.filter { $0.listIDs.contains("adguard-3") }
        #expect(tracking.map(\.listIDs) == [["adguard-3", "ublock-unbreak"]])
        #expect(groups.allSatisfy { $0.estimatedRules <= BlocklistGrouping.ruleLimit })
    }

    @Test("A group that would pass the limit goes on in a second list, and the exceptions come along to both")
    func splitsUnderTheLimit() {
        let lists = [
            (list("a", .ads), 60), (list("b", .ads), 30), (list("c", .regional), 25),
            (list("fix", .ads, exceptions: true), 10),
        ]
        let groups = BlocklistGrouping.groups(for: lists, limit: 100)
        #expect(groups.map(\.name) == ["ads", "ads-2"])
        #expect(groups[0].listIDs == ["a", "b", "fix"])
        #expect(groups[1].listIDs == ["c", "fix"])
        #expect(groups.allSatisfy { $0.estimatedRules <= 100 && !$0.isOverLimit })
    }

    @Test("A list too big for any group gets one of its own, marked over the limit, and never takes others along")
    func oversizedListStandsAlone() {
        let lists = [(list("small", .ads), 10), (list("huge", .ads), 500), (list("after", .ads), 10)]
        let groups = BlocklistGrouping.groups(for: lists, limit: 100)
        #expect(groups.map(\.listIDs) == [["small"], ["huge"], ["after"]])
        #expect(groups.map(\.isOverLimit) == [false, true, false])
    }

    @Test("Exception lists alone compile into nothing: there is nothing for them to except")
    func exceptionsAloneMakeNoGroup() {
        #expect(BlocklistGrouping.groups(for: [(list("fix", .ads, exceptions: true), 10)]).isEmpty)
        #expect(BlocklistGrouping.groups(for: []).isEmpty)
    }

    @Test("Kinds land in their group: regional with ads, social with annoyances, malware in badware")
    func kindsToGroups() {
        let lists = [
            (list("cookies", .annoyances), 1), (list("social", .social), 1), (list("phish", .malware), 1),
            (list("tr", .regional), 1), (list("ep", .privacy), 1),
        ]
        let groups = BlocklistGrouping.groups(for: lists)
        #expect(groups.map(\.name) == ["ads", "privacy", "badware", "annoyances"])
        #expect(groups[3].listIDs == ["cookies", "social"])
    }
}
