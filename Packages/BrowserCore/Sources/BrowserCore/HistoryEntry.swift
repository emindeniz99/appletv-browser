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
