//
//  BrowserStore+Library.swift
//  BrowserStore
//
//  History for the phone's Library (docs/remote.md, The Library on the phone): one page at a
//  time, searched by the database, and the deletes that take part of it: chosen entries, every
//  entry of a site, or every page visited since a moment (`HistoryClearRange` in BrowserCore).
//  Where a video stopped, its subtitle delay and its subtitle file tell what was watched, so a
//  delete takes them for the same pages or the same time, as Clear History takes them with
//  everything.
//

import BrowserCore
import Foundation
import SwiftData

extension BrowserStore {
    /// The newest `limit` visits from `offset`, of all history or of those whose title or address
    /// contains `query` (case and diacritics ignored). The data store filters, sorts and stops.
    public func historyPage(matching query: String, offset: Int, limit: Int) -> [HistoryEntry] {
        entries(Self.historyPageDescriptor(matching: query, offset: offset, limit: limit))
    }

    /// The query behind `historyPage`; tests read it to check the store pages in the data store.
    static func historyPageDescriptor(matching query: String, offset: Int, limit: Int) -> FetchDescriptor<VisitRecord> {
        let query = query.trimmingCharacters(in: .whitespaces)
        var descriptor =
            query.isEmpty
            ? Self.recentHistoryDescriptor(limit: limit, offset: offset)
            : Self.historyMatchesDescriptor(query, limit: limit)
        descriptor.fetchOffset = offset
        return descriptor
    }

    /// The visit with this id, or nil when it is gone.
    public func visit(id: UUID) -> HistoryEntry? {
        guard let number = VisitID.number(id) else { return nil }
        var descriptor = FetchDescriptor<VisitRecord>(predicate: #Predicate { $0.number == number })
        descriptor.fetchLimit = 1
        return entries(descriptor).first
    }

    /// Deletes the visits with these ids, and the video positions and subtitle delays of their
    /// pages. Returns how many visits went.
    @discardableResult
    public func removeVisits(ids: [UUID]) -> Int {
        guard !ids.isEmpty else { return 0 }
        let wanted = Set(ids.compactMap(VisitID.number))
        let predicate = #Predicate<VisitRecord> { wanted.contains($0.number) }
        let records = (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []
        let pages = Set(records.compactMap { URL(string: $0.address).map(Self.watchedPage) })
        for record in records { context.delete(record) }
        removeWatched { pages.contains($0) }
        saveOrReport("removed visits")
        return records.count
    }

    /// Delete All from This Site: every visit to `site` or its subdomains (`HistorySite`), with
    /// its pages' video positions and subtitle delays. The query narrows it to the addresses that
    /// contain the site's name; the site's own rule decides. Returns how many visits went.
    @discardableResult
    public func removeVisits(onSite site: String) -> Int {
        let site = site.lowercased()
        guard !site.isEmpty else { return 0 }
        var descriptor = FetchDescriptor<VisitRecord>(
            predicate: #Predicate { $0.address.localizedStandardContains(site) })
        descriptor.propertiesToFetch = [\.address, \.key]
        let records = ((try? context.fetch(descriptor)) ?? []).filter {
            URL(string: $0.address).map { HistorySite.contains($0, site: site) } ?? false
        }
        for record in records { context.delete(record) }
        removeWatched { page in
            URL(string: "https://" + page).map { HistorySite.contains($0, site: site) } ?? false
        }
        saveOrReport("removed a site's visits")
        return records.count
    }

    /// Every page last visited at `start` or later, and the video positions, subtitle delays and
    /// subtitle files saved since then. Returns how many visits went.
    @discardableResult
    public func removeVisits(since start: Date) -> Int {
        let visits = FetchDescriptor<VisitRecord>(predicate: #Predicate { $0.lastVisited >= start })
        let count = (try? context.fetchCount(visits)) ?? 0
        try? context.delete(model: VisitRecord.self, where: #Predicate { $0.lastVisited >= start })
        try? context.delete(model: ResumeRecord.self, where: #Predicate { $0.updated >= start })
        try? context.delete(model: SubtitleDelayRecord.self, where: #Predicate { $0.updated >= start })
        try? context.delete(model: SubtitleFileRecord.self, where: #Predicate { $0.updated >= start })
        saveOrReport("cleared recent history")
        return count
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

    /// Deletes the video positions, subtitle delays and subtitle files whose page (`watchedPage`, the
    /// first line of `PlaybackResume.key`) `matches`. Each is capped (500, 500 and 20), so reading
    /// their keys is bounded.
    private func removeWatched(_ matches: (String) -> Bool) {
        func page(_ key: String) -> String { String(key.prefix { $0 != "\n" }) }
        for record in (try? context.fetch(FetchDescriptor<ResumeRecord>())) ?? [] where matches(page(record.key)) {
            context.delete(record)
        }
        for record in (try? context.fetch(FetchDescriptor<SubtitleDelayRecord>())) ?? []
        where matches(page(record.key)) {
            context.delete(record)
        }
        var keys = FetchDescriptor<SubtitleFileRecord>()
        keys.propertiesToFetch = [\.key]
        for record in (try? context.fetch(keys)) ?? [] where matches(page(record.key)) {
            context.delete(record)
        }
    }
}
