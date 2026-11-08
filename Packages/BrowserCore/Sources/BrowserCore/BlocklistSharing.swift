//
//  BlocklistSharing.swift
//  BrowserCore
//
//  Block list choices are a profile's (owner, 2026-11-08), but the compiled lists are the
//  device's: one set is 77 MB in Caches and minutes of compiling on the TV. A compiled list is
//  named after its group and the digest of its JSON (`RuleListIdentifier`), and a group's JSON is
//  chosen by what the group is (`GroupSource.matches`: its name, its lists, its pruning), so two
//  profiles with the same choices want the same names and share them. What stays in the store is
//  what any profile wants; what is attached is what the active profile wants.
//

import Foundation

public enum BlocklistSharing {
    public struct Plan: Equatable, Sendable {
        /// For each profile (the active one first) and each of its entries, the source of the list
        /// it uses from the store: the first candidate the store has; nil when it has none.
        public var chosen: [[GroupSource?]]
        /// What the active profile still has to compile: for each of its entries the store has no
        /// candidate for, the first candidate. Everything else comes from the store.
        public var compile: [String]
        /// The store's lists that stay.
        public var keep: Set<String>
        /// Our lists in the store that no profile uses, the legacy single list included.
        public var remove: [String]
    }

    /// What to compile, keep and remove. `profiles` holds each profile's plan entries, the active
    /// profile's first; `attached` the lists the active profile has attached now (one may be an
    /// old list covering a compile, or a list whose successor failed to compile); `store` every
    /// identifier in the store with its file's date, when known.
    ///
    /// A list stays when a profile uses it (the first candidate of an entry that the store has),
    /// when it is attached, or when it is an inactive profile's own old list for a group whose new
    /// JSON it has not compiled yet (`BlocklistPlan.previousLists`): that profile gets it back
    /// first when it is active again, so its pages stay blocked while the new list compiles.
    /// Nothing that is not ours is ever removed.
    public static func plan(
        profiles: [[BlocklistPlan.Entry]], attached: Set<String>, store: [(identifier: String, modified: Date?)]
    ) -> Plan {
        let available = Set(store.map(\.identifier))
        let chosen = profiles.map { entries in
            entries.map { entry in entry.candidates.first { available.contains($0.identifier) } }
        }
        let claimed = Set(chosen.joined().compactMap { $0?.identifier }).union(attached)
        var keep = claimed
        for entries in profiles.dropFirst() {
            keep.formUnion(
                BlocklistPlan.previousLists(for: entries, attached: [], store: store, claimed: claimed).values)
        }
        let compile = zip(profiles.first ?? [], chosen.first ?? []).compactMap { entry, source in
            source == nil ? entry.candidates.first?.identifier : nil
        }
        return Plan(
            chosen: chosen, compile: compile, keep: keep,
            remove: RuleListIdentifier.stale(store.map(\.identifier), keeping: keep))
    }

    /// The name of the advanced-rule engine over `sources`' advanced rules: a digest of their
    /// digests in order (the engine keeps the first copy of a repeated rule, so order counts) and
    /// of `extra` (rules given at launch for testing). A group with no advanced rules adds
    /// nothing. Same groups, same engine, shared by every profile that uses them; a list turned
    /// off changes its group's advanced rules and so the engine, and its scriptlets go with it.
    public static func engineKey(for sources: [GroupSource], extra: String = "") -> String {
        let parts = sources.compactMap(\.advancedSHA256) + (extra.isEmpty ? [] : [extra])
        return RuleListIdentifier.sha256(Data(parts.joined(separator: "\n").utf8))
    }

    /// The engine key of a profile from its `Plan.chosen` row; nil when one of its groups has no
    /// list in the store yet (it gets an engine when it is active and has compiled them).
    public static func engineKey(chosen: [GroupSource?], extra: String = "") -> String? {
        let sources = chosen.compactMap { $0 }
        return sources.count == chosen.count ? engineKey(for: sources, extra: extra) : nil
    }
}
