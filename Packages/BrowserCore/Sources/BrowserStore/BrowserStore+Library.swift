//
//  BrowserStore+Library.swift
//  BrowserStore
//
//  History for the phone's Library (docs/remote.md, The Library on the phone): one page at a
//  time, searched as the address bar searches, and the deletes that take part of it: chosen
//  entries, every entry of a site, or every page visited since a moment (`HistoryClearRange` in
//  BrowserCore). Where a video stopped, its subtitle delay and its subtitle file tell what was
//  watched, so a delete takes them for the same pages or the same time, as Clear History takes
//  them with everything. A delete reads cold first and merges at once (docs/storage.md, History:
//  hot and cold); a page of history is answered once cold is in (`loadAllHistory`).
//

import BrowserCore
import Foundation

extension BrowserStore {
    /// The newest `limit` pages from `offset`, of all history or of those whose title or address
    /// contains `query` (case and diacritics ignored), given to `reply` once cold is read.
    public func historyPage(
        matching query: String, offset: Int, limit: Int, reply: @escaping ([HistoryEntry]) -> Void
    ) {
        loadAllHistory(reason: "phone") { [weak self] in
            reply(self?.historyMatches(query, limit: limit, offset: offset) ?? [])
        }
    }

    /// The page with this id, or nil when it is gone; cold is read when hot lacks it.
    public func visit(id: UUID) -> HistoryEntry? {
        finishHistory()
        if let row = visits.last(where: { $0.id == id }) { return row.entry }
        guard !coldLoaded else { return nil }
        waitForCold("phone")
        return visits.last { $0.id == id }?.entry
    }

    /// Deletes the pages with these ids, and the video positions, subtitle delays and subtitle
    /// files of their pages. Returns how many pages went. Every deletion here is written before it
    /// returns (`flush`): the user asked for it, and a kill a moment later must not bring the
    /// pages back.
    @discardableResult
    public func removeVisits(ids: [UUID]) -> Int {
        waitForCold("delete")
        let wanted = Set(ids)
        guard !wanted.isEmpty else { return 0 }
        let doomed = visits.filter { wanted.contains($0.id) }
        guard !doomed.isEmpty else { return 0 }
        let pages = Set(doomed.compactMap { URL(string: $0.u).map(Self.watchedPage) })
        visits.removeAll { wanted.contains($0.id) }
        historyRewritten()
        removeWatched { pages.contains($0) }
        flush()
        return doomed.count
    }

    /// Delete All from This Site: every page of `site` or its subdomains (`HistorySite`), with its
    /// pages' video positions, subtitle delays and subtitle files. Returns how many pages went.
    @discardableResult
    public func removeVisits(onSite site: String) -> Int {
        waitForCold("delete")
        let site = site.lowercased()
        guard !site.isEmpty else { return 0 }
        let before = visits.count
        visits.removeAll { URL(string: $0.u).map { HistorySite.contains($0, site: site) } ?? false }
        let removed = before - visits.count
        if removed > 0 { historyRewritten() }
        removeWatched { page in
            URL(string: "https://" + page).map { HistorySite.contains($0, site: site) } ?? false
        }
        flush()
        return removed
    }

    /// Every page last visited at `start` or later, and the video positions, subtitle delays,
    /// subtitle files, Recent Searches and pages sent from a phone saved since then. Returns how many pages went.
    @discardableResult
    public func removeVisits(since start: Date) -> Int {
        waitForCold("delete")
        func since(_ seconds: Int) -> Bool { StoredTime.date(seconds) >= start }
        let before = visits.count
        visits.removeAll { since($0.d) }
        let removed = before - visits.count
        if removed > 0 { historyRewritten() }
        let counts = (positions.count, delays.count, subtitleRows.count, searches.count, sent.count)
        positions.removeAll { since($0.u) }
        delays.removeAll { since($0.u) }
        subtitleRows.removeAll { since($0.u) }
        searches.removeAll { since($0.u) }
        sent.removeAll { since($0.u) }
        if positions.count != counts.0 { changed(.positions) }
        if delays.count != counts.1 { changed(.delays) }
        if subtitleRows.count != counts.2 { changed(.subtitles) }
        if searches.count != counts.3 { changed(.searches) }
        if sent.count != counts.4 { changed(.sent) }
        flush()
        return removed
    }

    /// A page as the first line of `PlaybackResume.key` names it: without its fragment, then
    /// `URL.normalizedForComparison`.
    static func watchedPage(_ url: URL) -> String {
        guard url.fragment != nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.normalizedForComparison
        }
        components.fragment = nil
        return (components.url ?? url).normalizedForComparison
    }

    /// Deletes the video positions, subtitle delays and subtitle files whose page (`watchedPage`,
    /// the first line of `PlaybackResume.key`) `matches`, and that page from those a phone sent.
    private func removeWatched(_ matches: (String) -> Bool) {
        func page(_ key: String) -> String { String(key.prefix { $0 != "\n" }) }
        let counts = (positions.count, delays.count, subtitleRows.count)
        positions.removeAll { matches(page($0.k)) }
        delays.removeAll { matches(page($0.k)) }
        subtitleRows.removeAll { matches(page($0.k)) }
        if positions.count != counts.0 { changed(.positions) }
        if delays.count != counts.1 { changed(.delays) }
        if subtitleRows.count != counts.2 { changed(.subtitles) }
        removeSentPages { matches(Self.watchedPage($0)) }
    }
}
