//
//  TabOrder.swift
//  BrowserCore
//
//  The one order of the open tabs (DESIGN.md, All Tabs): the grid and the sidebar of stage 6 list
//  the same tabs in the same order, one side of the switch at a time. The order is the array the tab
//  manager keeps. A side is a view of it: the normal tabs in their order, or the private tabs in
//  theirs. So the normal side is also, in the same order, what `PrivateTabs.savedSession` writes,
//  and showing the private tabs apart changes nothing on disk: a private tab never reaches a file,
//  whichever side the screen shows.
//

import Foundation

/// Which side of the "N Tabs | Private N" switch a tab is on.
public enum TabSide: Hashable, Sendable {
    case normal, `private`
}

public struct TabOrder: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public var id: UUID
        public var isPrivate: Bool

        public init(id: UUID, isPrivate: Bool) {
            self.id = id
            self.isPrivate = isPrivate
        }
    }

    /// Every tab, in the order the tab manager keeps them.
    public private(set) var entries: [Entry]

    public init(_ entries: [Entry]) {
        self.entries = entries
    }

    public init(_ tabs: [(id: UUID, isPrivate: Bool)]) {
        self.init(tabs.map { Entry(id: $0.id, isPrivate: $0.isPrivate) })
    }

    /// The tabs of `side`, in order.
    public func ids(on side: TabSide) -> [UUID] {
        entries.filter { Self.side(of: $0) == side }.map(\.id)
    }

    public func count(on side: TabSide) -> Int {
        entries.reduce(0) { $0 + (Self.side(of: $1) == side ? 1 : 0) }
    }

    public func side(of id: UUID) -> TabSide? {
        entries.first { $0.id == id }.map(Self.side(of:))
    }

    /// The side the switch opens on: the current tab's, and the normal side when no tab is current.
    public func openingSide(current: UUID?) -> TabSide {
        current.flatMap(side(of:)) ?? .normal
    }

    /// The tab `step` places after `id` on its own side (before it for a negative step), round
    /// from the last to the first: a game controller's bumpers (C2). Nil when `id` is not a tab
    /// here or is alone on its side.
    public func neighbor(of id: UUID, step: Int) -> UUID? {
        guard let side = side(of: id) else { return nil }
        let ids = ids(on: side)
        guard ids.count > 1, let index = ids.firstIndex(of: id) else { return nil }
        let count = ids.count
        return ids[((index + step) % count + count) % count]
    }

    /// Moves tab `id` to `position` among its own side's tabs (0 is the first). The other side's
    /// order does not change, and a position past the end puts the tab last. False when `id` is not
    /// a tab here.
    @discardableResult
    public mutating func move(_ id: UUID, toPosition position: Int) -> Bool {
        guard let from = entries.firstIndex(where: { $0.id == id }) else { return false }
        let moved = entries.remove(at: from)
        let side = Self.side(of: moved)
        let siblings = entries.indices.filter { Self.side(of: entries[$0]) == side }
        let wanted = max(0, position)
        if wanted < siblings.count {
            entries.insert(moved, at: siblings[wanted])
        } else if let last = siblings.last {
            entries.insert(moved, at: last + 1)
        } else {
            entries.insert(moved, at: min(from, entries.count))
        }
        return true
    }

    private static func side(of entry: Entry) -> TabSide { entry.isPrivate ? .private : .normal }
}
