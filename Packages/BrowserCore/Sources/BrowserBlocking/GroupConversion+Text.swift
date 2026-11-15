//
//  GroupConversion+Text.swift
//  BrowserBlocking
//
//  A group's text as the converter gets it. Here and not in BrowserCore with the rest of
//  `GroupConversion`, because `ScriptletTrust` reads each rule with the converter's own code.
//

import BrowserCore
import Foundation

extension GroupConversion {
    /// The text the converter gets for a group, from each list's raw text in the group's order:
    /// checked to be a filter list, its includes fetched with `include`, the scriptlets it may
    /// not call removed (`ScriptletTrust`), and a list of the hosts group pruned of `covered`,
    /// the hosts the other groups block (`HostPruning`).
    public static func text(
        _ raws: [(list: Blocklist, raw: String)], covered: Set<String>,
        include: @Sendable (URL) async throws -> String
    ) async throws(ConversionFailure) -> String {
        try await prepare(raws, covered: covered, include: include).text
    }

    /// `text`, and for each list that lost `trusted-` scriptlet rules (`ScriptletTrust`) how many,
    /// its includes counted: what the TV asks about for a list added by address.
    public static func prepare(
        _ raws: [(list: Blocklist, raw: String)], covered: Set<String>,
        include: @Sendable (URL) async throws -> String
    ) async throws(ConversionFailure) -> (text: String, dropped: [String: Int]) {
        var texts: [String] = []
        var dropped: [String: Int] = [:]
        for (list, raw) in raws {
            guard BlocklistRefresh.looksLikeFilterList(raw) else {
                throw .notFilterList(list: list.id, bytes: raw.utf8.count)
            }
            let expanded: String
            do {
                expanded = try await FilterListText.expand(raw, base: list.url, fetch: include)
            } catch let error as FilterListText.IncludeError {
                throw .includeFailed(list: list.id, reason: "\(error.name) is past the include limits or the folder")
            } catch {
                throw .includeFailed(list: list.id, reason: "\(error)")
            }
            let (text, count) = ScriptletTrust.split(expanded, for: list)
            if count > 0 { dropped[list.id] = count }
            texts.append(list.group == HostPruning.group ? HostPruning.prune(text, covered: covered) : text)
        }
        return (texts.joined(separator: "\n"), dropped)
    }
}
