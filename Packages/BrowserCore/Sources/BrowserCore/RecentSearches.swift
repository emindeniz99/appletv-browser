//
//  RecentSearches.swift
//  BrowserCore
//
//  Recent Searches on the search screen before anything is typed, as Safari shows them (owner,
//  2026-12-05): the words a normal tab sent to a search engine from the search screen, newest
//  first, per profile, next to history in the store and cleared with it. An address typed or a
//  site picked is not a search and is not kept. Private tabs and Guest neither keep nor show them.
//

import Foundation

/// One search as the profile keeps it, and as a backup carries it.
public struct RecentSearch: Codable, Equatable, Sendable {
    /// What was typed (or the suggestion picked), as it was sent.
    public var text: String
    public var searched: Date

    public init(text: String, searched: Date) {
        self.text = text
        self.searched = searched
    }
}

public enum RecentSearches {
    /// How many are kept, which is how many the search screen shows. Five rows fit under the
    /// keyboard beside the Favorites; a search older than the fifth is never shown, so it is not kept.
    public static let limit = 5
    /// A search longer than this is kept cut to it: the row shows one line.
    public static let maxLength = 200

    /// Whether `input`, submitted on the search screen, goes to a search engine as a search: a
    /// keyword search, or words the default engine searches for. An address is not.
    public static func isSearch(_ input: String, engines: SearchEngines) -> Bool {
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return false }
        if engines.keywordSearch(typed) != nil { return true }
        let engine = engines.defaultEngine
        return URLResolver.url(from: typed, engine: engine) == engine.searchURL(for: typed)
    }

    /// `list` (newest first) after `input` was submitted at `date`. Nothing changes for a private
    /// tab or Guest (`isPrivate`) or for an address. A search already in the list moves to the top
    /// rather than showing twice; past `limit` the oldest goes.
    public static func adding(
        _ input: String, to list: [RecentSearch], engines: SearchEngines, isPrivate: Bool, at date: Date
    ) -> [RecentSearch] {
        guard !isPrivate, isSearch(input, engines: engines) else { return list }
        let text = String(input.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
        let rest = list.filter { $0.text.caseInsensitiveCompare(text) != .orderedSame }
        return Array(([RecentSearch(text: text, searched: date)] + rest).prefix(limit))
    }

    /// A restore's searches with the profile's: Replace takes the file's, Merge both; either way
    /// newest first, one of each text, at most `limit`. Empty or overlong texts are left out.
    public static func restored(_ file: [RecentSearch], here: [RecentSearch], replace: Bool) -> [RecentSearch] {
        var seen = Set<String>()
        let clean = file.compactMap { search -> RecentSearch? in
            let text = search.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= maxLength else { return nil }
            return RecentSearch(text: text, searched: search.searched)
        }
        return ((replace ? [] : here) + clean)
            .sorted { $0.searched > $1.searched }
            .filter { seen.insert($0.text.lowercased()).inserted }
            .prefix(limit)
            .map { $0 }
    }
}
