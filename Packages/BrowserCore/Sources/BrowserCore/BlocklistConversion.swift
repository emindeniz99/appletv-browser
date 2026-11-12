//
//  BlocklistConversion.swift
//  BrowserCore
//
//  Converting one group of block lists on the device, around the converter: the lists the group
//  names, their text made ready for it, and the check of what it made. Every way a conversion ends
//  short of new JSON is a `ConversionFailure` that names the step and the numbers, and the app
//  writes it to the diagnostics log. Before this, a group could fail with no line at all: a list
//  turned on in Settings stayed unconverted and nothing said why
//  (docs/bugs/2026-11-08-list-never-took-effect.md, 2026-11-08).
//

import Foundation

/// Why converting a group on the device stopped. The group keeps its last good JSON.
public enum ConversionFailure: Error, Equatable, Sendable {
    /// A list of the group is in neither catalog any more.
    case listNotInCatalog(String)
    /// A list has no cached text, and fetching it failed.
    case noText(list: String, reason: String)
    /// A list's text is HTML, JSON, or has no rules.
    case notFilterList(list: String, bytes: Int)
    /// One of a list's `!#include` files could not be fetched, or is not allowed.
    case includeFailed(list: String, reason: String)
    /// The converter threw.
    case converterFailed(String)
    /// The converter made more rules than one compiled list may hold.
    case overLimit(rules: Int, limit: Int)
    /// The JSON or the advanced rules could not be written to Caches.
    case saveFailed(String)

    /// The diagnostics line: the group, the step that stopped, why, and what stays in use.
    public func message(group: String) -> String {
        "Block list group \(group) was not converted (\(step)): \(reason); it keeps its last good JSON"
    }

    public var step: String {
        switch self {
        case .listNotInCatalog, .noText, .notFilterList: "reading the lists"
        case .includeFailed: "fetching includes"
        case .converterFailed: "converting"
        case .overLimit: "checking the rule count"
        case .saveFailed: "saving"
        }
    }

    public var reason: String {
        switch self {
        case .listNotInCatalog(let list): "\(list) is in no catalog"
        case .noText(let list, let reason): "no text for \(list), \(reason)"
        case .notFilterList(let list, let bytes): "\(list) is not a filter list (\(BlocklistRefresh.size(bytes)))"
        case .includeFailed(let list, let reason): "an include of \(list) failed: \(reason)"
        case .converterFailed(let reason): reason
        case .overLimit(let rules, let limit): "\(rules) rules, over WebKit's limit of \(limit)"
        case .saveFailed(let reason): reason
        }
    }
}

public enum GroupConversion {
    /// The catalog entries of `group`'s lists, in its order. A list the group names in
    /// `trustedLists` (a list added by address whose trusted rules the profile allowed) is trusted.
    public static func lists(for group: BlocklistGroup, in catalog: [Blocklist]) throws(ConversionFailure)
        -> [Blocklist]
    {
        try group.listIDs.map { id throws(ConversionFailure) in
            guard var list = catalog.first(where: { $0.id == id }) else { throw .listNotInCatalog(id) }
            if group.trustedLists.contains(id) { list.isTrusted = true }
            return list
        }
    }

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

    /// Whether one compiled list can hold `result`. WebKit refuses a list past the limit, so a
    /// group over it keeps its last good JSON, and the failure says by how much.
    public static func check(_ result: ConvertedRules, limit: Int = BlocklistGrouping.ruleLimit)
        throws(ConversionFailure)
    {
        guard result.rules <= limit else { throw .overLimit(rules: result.rules, limit: limit) }
    }
}
