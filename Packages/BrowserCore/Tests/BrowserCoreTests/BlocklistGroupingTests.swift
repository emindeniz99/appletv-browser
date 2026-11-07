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

    @Test("The default lists make the owner's four groups, each carrying uBlock's Unbreak exceptions")
    func defaultGroups() {
        let counts: [String: Int] = [
            "ublock-filters": 3_000, "ublock-quick-fixes": 200, "ublock-unbreak": 1_400, "easylist": 60_000,
            "adguard-13": 3_800, "easyprivacy": 56_000, "ublock-privacy": 1_000, "plowe-0": 3_600,
            "ublock-badware": 4_800, "adguard-11": 5_000, "adguard-15": 116_000,
        ]
        let groups = BlocklistGrouping.groups(
            for: BlocklistCatalog.defaults.map { ($0, counts[$0.id] ?? 0) })
        #expect(groups.map(\.name) == ["ads", "privacy", "badware", "hosts"])
        #expect(
            groups[0].listIDs == [
                "ublock-filters", "ublock-quick-fixes", "easylist", "adguard-13", "adguard-11", "ublock-unbreak",
            ])
        #expect(groups[1].listIDs == ["easyprivacy", "ublock-privacy", "plowe-0", "ublock-unbreak"])
        #expect(groups[2].listIDs == ["ublock-badware", "ublock-unbreak"])
        // The DNS filter, pruned to fit, after the groups it is pruned against.
        #expect(groups[3].listIDs == ["adguard-15", "ublock-unbreak"])
        #expect(!groups[3].isOverLimit)
        #expect(groups.allSatisfy { $0.listIDs.last == "ublock-unbreak" })
        #expect(groups[0].estimatedRules == 3_000 + 200 + 60_000 + 3_800 + 5_000 + 1_400)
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
