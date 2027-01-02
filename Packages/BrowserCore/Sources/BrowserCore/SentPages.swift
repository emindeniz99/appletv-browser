//
//  SentPages.swift
//  BrowserCore
//
//  From Your Phone on the start page (DESIGN.md, The start page; owner, 2027-01-02): the pages a
//  phone sent to the TV, newest first, per profile, next to history in the store and cleared with it.
//  A page is sent when a phone shares it (Open on TV) or opens an address in its Type tab. A search
//  typed there is not a page, and a bookmark, a saved page or a history entry opened from the phone's
//  Library is the TV's own. A page is kept once it has opened in a normal tab, at the moment history
//  keeps it: nothing of a private tab or Guest, nothing Allowed Websites Only refused, and a link
//  that redirects is kept as the page it led to.
//

import Foundation

/// One page a phone sent, as the profile keeps it.
public struct SentPage: Equatable, Sendable, Identifiable {
    public var title: String
    public var url: URL
    public var sent: Date

    public init(title: String, url: URL, sent: Date) {
        self.title = title
        self.url = url
        self.sent = sent
    }

    /// One row per page, compared as history compares.
    public var id: String { url.normalizedForComparison }
}

public enum SentPages {
    /// How many are kept, which is how many the shelf shows: a page past it would never show.
    public static let limit = StartPageShelf.sentFromPhone.limit

    /// Whether `input`, which a phone typed for the TV to open, is a page and not a search.
    public static func isPage(_ input: String, engines: SearchEngines) -> Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !RecentSearches.isSearch(input, engines: engines)
    }

    /// `list` (newest first) after `page` opened. A page sent again moves to the front rather than
    /// showing twice; past `limit` the oldest goes.
    public static func adding(_ page: SentPage, to list: [SentPage]) -> [SentPage] {
        Array(([page] + list.filter { $0.id != page.id }).prefix(limit))
    }
}
