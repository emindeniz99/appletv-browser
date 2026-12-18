//
//  AddressCompletion.swift
//  BrowserCore
//
//  Address completion on the search screen (C35). The field is tvOS's own (`UISearchController`)
//  and nothing writes it while it is edited (AddressSearchView), so the completion is a row, the
//  first one, not text written after the cursor: typing "yo" puts the site the person visits most
//  that starts with "yo" at the top.
//
//  What completes: the typed text, without `https://` and `www.`, is the start of a host (then the
//  row opens the site's front page, as Firefox autofills an origin) or, with a "/" in it, the start
//  of a page's address (then the row opens that page). Which one wins: frecency, the visits weighed
//  by how long ago the last one was, with a 30-day half-life, as Firefox's frecency decays; a
//  bookmark counts as one visit today. The comparison with the other rules is in
//  docs/roadmap/candidates/c35-inline-address-completion.md.
//

import Foundation

public enum AddressCompletion {
    /// A page the completion may come from: a visited page or a bookmark.
    public struct Candidate: Sendable, Equatable {
        public var id: UUID
        public var title: String
        public var url: URL
        public var visitCount: Int
        /// Nil for a bookmark that is not in history.
        public var lastVisited: Date?
        public var isBookmark: Bool

        public init(id: UUID, title: String, url: URL, visitCount: Int, lastVisited: Date?, isBookmark: Bool) {
            self.id = id
            self.title = title
            self.url = url
            self.visitCount = visitCount
            self.lastVisited = lastVisited
            self.isBookmark = isBookmark
        }

        public init(_ entry: HistoryEntry) {
            self.init(
                id: entry.id, title: entry.title, url: entry.url, visitCount: entry.visitCount,
                lastVisited: entry.lastVisited, isBookmark: false)
        }
    }

    /// A visit's weight halves every 30 days, as Firefox's frecency does.
    public static let halfLifeDays = 30.0
    /// What a bookmark adds: one visit today. A bookmark the person never opened still completes,
    /// and a site they visit often still beats one they only saved.
    public static let bookmarkWeight = 1.0

    /// The typed text as completion compares it: lower case, without `http://`, `https://` and
    /// `www.`; nil when it cannot be the start of an address (nothing typed, or a space in it, which
    /// makes it words to search for).
    public static func typedAddress(_ text: String) -> String? {
        var typed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://"] where typed.hasPrefix(scheme) { typed.removeFirst(scheme.count) }
        if typed.hasPrefix("www.") { typed.removeFirst(4) }
        guard !typed.isEmpty, !typed.contains(where: \.isWhitespace) else { return nil }
        return typed
    }

    /// Whether a page whose `URL.normalizedForComparison` is `key` can complete `typed`
    /// (`typedAddress`): its host starts with it, or, when `typed` has a "/", its address does. The
    /// store filters history with this, so it stays a cheap string test.
    public static func matches(key: String, typed: String) -> Bool {
        if typed.contains("/") {
            return key.range(of: typed, options: [.anchored, .caseInsensitive]) != nil
                || (key + "/").range(of: typed, options: [.anchored, .caseInsensitive]) != nil
        }
        return host(ofKey: key).range(of: typed, options: [.anchored, .caseInsensitive]) != nil
    }

    /// A page's weight: its visits, halved for every 30 days since the last, plus `bookmarkWeight`
    /// for a bookmark.
    public static func score(_ candidate: Candidate, now: Date) -> Double {
        var score = candidate.isBookmark ? bookmarkWeight : 0
        if let last = candidate.lastVisited {
            let days = max(0, now.timeIntervalSince(last)) / 86_400
            score += Double(max(candidate.visitCount, 0)) * pow(0.5, days / halfLifeDays)
        }
        return score
    }

    /// The completion for `text`, or nil when nothing the person visited or saved starts with it, or
    /// the text is already the whole address (the Go to row opens it).
    ///
    /// Without a "/" the candidates are grouped by host (`www.` and the scheme do not count), each
    /// group weighs the sum of its pages, and the row opens the heaviest host's front page; https
    /// when any of its pages was https. With a "/" each page stands alone. Among equal weights the
    /// shorter address wins, then the first in alphabetical order, so the row does not change
    /// between two keystrokes that leave the weights as they were.
    public static func best(for text: String, in candidates: [Candidate], now: Date) -> SiteMatch? {
        guard let typed = typedAddress(text) else { return nil }
        let byPage = typed.contains("/")
        var groups: [String: [Candidate]] = [:]
        for candidate in candidates {
            let key = candidate.url.normalizedForComparison
            guard isWebAddress(candidate.url), matches(key: key, typed: typed) else { continue }
            groups[byPage ? key : host(ofKey: key), default: []].append(candidate)
        }
        let weighed = groups.map { key, pages in
            (key: key, pages: pages, score: pages.map { score($0, now: now) }.reduce(0, +))
        }
        guard
            let winner = weighed.max(by: { a, b in
                if a.score != b.score { return a.score < b.score }
                if a.key.count != b.key.count { return a.key.count > b.key.count }
                return a.key > b.key
            }),
            winner.key.lowercased() != typed, winner.key.lowercased() + "/" != typed
        else { return nil }
        let pages = winner.pages.sorted { score($0, now: now) > score($1, now: now) }
        let lead = pages.first { !$0.isBookmark } ?? pages[0]
        if byPage {
            let title = pages.first { !$0.title.isEmpty }?.title ?? ""
            return SiteMatch(id: lead.id, title: title, url: lead.url, isBookmark: pages.contains(where: \.isBookmark))
        }
        // The front page: the visited host (with its `www.` and port), https if any page was.
        guard var parts = URLComponents(url: lead.url, resolvingAgainstBaseURL: false) else { return nil }
        if pages.contains(where: { $0.url.scheme?.lowercased() == "https" }) { parts.scheme = "https" }
        parts.user = nil
        parts.password = nil
        parts.path = "/"
        parts.query = nil
        parts.fragment = nil
        guard let front = parts.url else { return nil }
        // The front page's own title when it was visited or saved; else the row shows the host.
        let home = pages.first { $0.url.normalizedForComparison == winner.key && !$0.title.isEmpty }
        return SiteMatch(
            id: home?.id ?? lead.id, title: home?.title ?? "", url: front,
            isBookmark: pages.contains { $0.isBookmark && $0.url.normalizedForComparison == winner.key })
    }

    /// The address "Edit Address" puts in the field before anything is typed: the page's address
    /// when it is a web page, nil for the start page and the app's own pages.
    public static func editableAddress(_ url: URL?) -> String? {
        guard let url, isWebAddress(url) else { return nil }
        return url.absoluteString
    }

    private static func isWebAddress(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The host (with its port) of a `normalizedForComparison` key: up to its first "/", "?" or "#".
    private static func host(ofKey key: String) -> String {
        guard let end = key.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) else { return key }
        return String(key[..<end])
    }
}
