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

/// Whether a tab past the limit keeps its web view (`LiveEngines.trim`).
public enum LiveEngineKeep: Equatable, Sendable {
    /// It gives it up.
    case no
    /// It keeps it while there is room past the limit (`LiveEngines.extra`); the oldest goes first.
    case kept
    /// It keeps it however many others do: the native player's tab.
    case always
}

public struct LiveEngines<ID: Hashable>: Sendable where ID: Sendable {
    /// Tabs that may hold a web view, most recently used first.
    public private(set) var order: [ID] = []
    public let limit: Int
    /// How many kept tabs may hold a web view past `limit`.
    public let extra: Int

    public init(limit: Int, extra: Int = 0) {
        self.limit = limit
        self.extra = extra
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
    /// that cannot yet; that tab stays tracked for the next pass. Past the limit, up to `extra` tabs
    /// that `keep` keeps are not asked and stay in the order with their web view; with more, the
    /// oldest `.kept` ones are asked, never an `.always` one. A kept tab inside the limit takes one
    /// of its places. So the web views number at most `limit + extra`, plus an `.always` tab past
    /// them and the tabs that could not let go yet.
    public mutating func trim(
        keeping keep: (ID) -> LiveEngineKeep = { _ in .no }, suspending suspend: (ID) -> Bool
    ) {
        let past = Array(order.dropFirst(limit))
        let keeps = past.map(keep)
        var stays = Set(past.indices.filter { keeps[$0] != .no })
        var over = stays.count - extra
        for index in past.indices.reversed() where over > 0 && keeps[index] == .kept {
            stays.remove(index)
            over -= 1
        }
        for (index, id) in past.enumerated() where !stays.contains(index) && suspend(id) {
            order.removeAll { $0 == id }
        }
    }
}
