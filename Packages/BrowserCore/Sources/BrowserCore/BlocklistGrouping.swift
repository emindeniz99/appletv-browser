//
//  BlocklistGrouping.swift
//  BrowserCore
//
//  WebKit compiles each content rule list on its own, takes at most 150,000 rules in one, and
//  applies a list's exceptions (`ignore-previous-rules`) only to the rules in the same list. The
//  converter also drops a rule that an exception in the same input overrides. So the enabled
//  lists are packed into a few compiled lists ("groups") by kind: uBlock's own exceptions must
//  sit next to the EasyList rules they fix, and an exception-only list joins every group.
//

import Foundation

public struct BlocklistGroup: Equatable, Sendable {
    /// "ads", "privacy", "badware", "annoyances"; a group too big for one list continues in
    /// "ads-2" and so on.
    public var name: String
    /// The lists in the order they are converted, exception-only lists last.
    public var listIDs: [String]
    /// The rules expected after conversion, from each list's last measured count.
    public var estimatedRules: Int
    /// One list alone is past the limit; the converter keeps its first 150,000 rules.
    public var isOverLimit: Bool
    /// For the hosts group, the lists of the other groups it is pruned against (`HostPruning`),
    /// sorted; empty for every other group. Part of what the group is: the same lists pruned
    /// against other lists make other JSON, so a profile with another list off elsewhere needs
    /// its own hosts group.
    public var prunedAgainst: [String]
    /// For the group of lists added by address, those whose `trusted-` scriptlets the profile
    /// allowed (`CustomBlocklist.trustedRules`), in the group's order; empty for every other group.
    /// Part of what the group is, as `prunedAgainst` is: the same lists with other answers make
    /// other advanced rules, so a profile that did not allow them gets a group of its own.
    public var trustedLists: [String]

    public init(
        name: String, listIDs: [String], estimatedRules: Int, isOverLimit: Bool = false, prunedAgainst: [String] = [],
        trustedLists: [String] = []
    ) {
        self.name = name
        self.listIDs = listIDs
        self.estimatedRules = estimatedRules
        self.isOverLimit = isOverLimit
        self.prunedAgainst = prunedAgainst
        self.trustedLists = trustedLists
    }
}

public enum BlocklistGrouping {
    /// WebKit's limit for one compiled content rule list.
    public static let ruleLimit = 150_000

    /// The groups in the order they are compiled and attached. "hosts" comes last: it is pruned
    /// against the others (`HostPruning`).
    public static let order = ["ads", "privacy", "badware", "annoyances", customGroup, HostPruning.group]

    /// The group of the lists added by address. Its own, so adding one converts only it, and the
    /// bundled groups stay as they were built.
    public static let customGroup = "custom"

    /// The group a kind of list joins. Regional ad lists go with the ad lists, so the shared
    /// exceptions reach them; social widgets go with the other annoyances.
    public static func group(for kind: BlocklistKind) -> String {
        switch kind {
        case .ads, .regional, .other: "ads"
        case .privacy: "privacy"
        case .malware: "badware"
        case .annoyances, .social: "annoyances"
        case .custom: customGroup
        }
    }

    /// Packs `lists` (each with its expected rule count) into compiled lists of at most `limit`
    /// rules. A list is never split. Exception-only lists are added to every group, after the
    /// others, and count against each. A group whose lists do not fit goes on in a second one
    /// ("ads-2"), which loses the first one's exceptions. A list larger than the room on its own
    /// gets a group to itself, marked over the limit. With no blocking lists there are no groups.
    public static func groups(for lists: [(list: Blocklist, rules: Int)], limit: Int = ruleLimit) -> [BlocklistGroup] {
        let exceptions = lists.filter { $0.list.isExceptionList }
        let exceptionIDs = exceptions.map(\.list.id)
        let exceptionRules = exceptions.reduce(0) { $0 + $1.rules }
        let room = max(0, limit - exceptionRules)
        let blocking = lists.filter { !$0.list.isExceptionList }
        let names = blocking.map(\.list.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let ordered = order.filter(names.contains) + names.filter { !order.contains($0) }.sorted()

        var result: [BlocklistGroup] = []
        for name in ordered {
            var parts: [(ids: [String], rules: Int, over: Bool)] = []
            for entry in blocking where entry.list.group == name {
                if entry.rules > room {
                    parts.append(([entry.list.id], entry.rules, true))
                } else if let last = parts.indices.last, parts[last].rules + entry.rules <= room {
                    parts[last].ids.append(entry.list.id)
                    parts[last].rules += entry.rules
                } else {
                    parts.append(([entry.list.id], entry.rules, false))
                }
            }
            for (index, part) in parts.enumerated() {
                result.append(
                    BlocklistGroup(
                        name: index == 0 ? name : "\(name)-\(index + 1)", listIDs: part.ids + exceptionIDs,
                        estimatedRules: part.rules + exceptionRules, isOverLimit: part.over))
            }
        }
        let all = result.map { (name: $0.name, listIDs: $0.listIDs) }
        for index in result.indices {
            result[index].prunedAgainst = prunedAgainst(
                group: result[index].name, listIDs: result[index].listIDs, among: all)
        }
        return result
    }

    /// The lists a hosts group (`HostPruning.group`, or one it continues in) is pruned against:
    /// every list of the other groups, its own excepted, sorted. Empty for any other group. The
    /// app prunes against exactly these, and the build against the other default lists, which are
    /// the other bundled groups' lists, so the same formula over the manifest's groups gives a
    /// bundled hosts group's pruning. Lists added by address are left out: pruning against them
    /// would only drop a few duplicates, and would make the TV convert the hosts group (the
    /// largest list there is) again for every list added.
    public static func prunedAgainst(
        group: String, listIDs: [String], among groups: [(name: String, listIDs: [String])]
    ) -> [String] {
        guard group == HostPruning.group || group.hasPrefix(HostPruning.group + "-") else { return [] }
        let others = Set(
            groups.filter { $0.name != group && !isCustom($0.name) }.flatMap(\.listIDs)
                .filter { !$0.hasPrefix(CustomBlocklist.idPrefix) })
        return others.subtracting(listIDs).sorted()
    }

    /// Whether `name` is the group of lists added by address, or one it continues in.
    public static func isCustom(_ name: String) -> Bool {
        name == customGroup || name.hasPrefix(customGroup + "-")
    }
}
