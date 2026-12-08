//
//  LiveEngines.swift
//  BrowserCore
//
//  Apple TV memory is tight, so only the most recently used tabs keep a live web view. This is
//  the order they were used in and which ones are past the limit. A tab that cannot let go of
//  its web view yet (it is loading) stays in the order, so it is suspended on a later pass
//  instead of being forgotten with its web view still alive.
//

import Foundation

public struct LiveEngines<ID: Hashable>: Sendable where ID: Sendable {
    /// Tabs that may hold a web view, most recently used first.
    public private(set) var order: [ID] = []
    public let limit: Int

    public init(limit: Int) {
        self.limit = limit
    }

    /// The user is on `id` now.
    public mutating func use(_ id: ID) {
        order.removeAll { $0 == id }
        order.insert(id, at: 0)
    }

    /// The tab closed.
    public mutating func remove(_ id: ID) {
        order.removeAll { $0 == id }
    }

    public mutating func removeAll() {
        order.removeAll()
    }

    /// Asks each tab past the limit to give up its web view. `suspend` returns false for a tab
    /// that cannot yet; that tab stays tracked for the next pass. A tab `keep` keeps is not asked: it
    /// stays in the order with its web view. So the web views number at most the limit plus the kept
    /// tabs past it (and the tabs that could not let go yet); a kept tab inside the limit takes one
    /// of its places.
    public mutating func trim(keeping keep: (ID) -> Bool = { _ in false }, suspending suspend: (ID) -> Bool) {
        for id in order.dropFirst(limit) where !keep(id) && suspend(id) {
            order.removeAll { $0 == id }
        }
    }
}
