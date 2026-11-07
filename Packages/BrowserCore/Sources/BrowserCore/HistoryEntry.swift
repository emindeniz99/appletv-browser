//
//  HistoryEntry.swift
//  BrowserCore
//
//  A visited page as the app shows it; the store keeps them (BrowserStore).
//

import Foundation

public struct HistoryEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public var lastVisited: Date
    public var visitCount: Int

    public init(id: UUID = UUID(), title: String, url: URL, lastVisited: Date, visitCount: Int) {
        self.id = id
        self.title = title
        self.url = url
        self.lastVisited = lastVisited
        self.visitCount = visitCount
    }
}

public enum HistoryTitle {
    /// The title to write into the history entry of `url` after the tab's title changed from
    /// `oldTitle` to `newTitle`, or nil to write nothing. A page often sets `document.title` after
    /// it finished loading (single-page apps, pages that fill it from script), so the entry made
    /// at the end of the load would otherwise keep an empty or stale title. A private tab writes
    /// no history, a reader view's title is not the page's, and only http(s) pages are recorded.
    public static func update(
        oldTitle: String, newTitle: String, url: URL?, isPrivate: Bool, isReaderActive: Bool
    ) -> (title: String, url: URL)? {
        guard !isPrivate, !isReaderActive, let url, let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else { return nil }
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, newTitle != oldTitle else { return nil }
        return (title, url)
    }
}
