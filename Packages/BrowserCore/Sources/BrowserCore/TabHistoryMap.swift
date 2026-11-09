//
//  TabHistoryMap.swift
//  BrowserCore
//
//  Tab History as a tree map (owner, 2026-11-09: direction B of
//  docs/design/2026-11-08-tab-history-mockup.html). The tree is drawn as lines, like a subway map:
//  WebKit's back and forward list is the main line (lane 0), and every branch is a line of its
//  own above the page it was opened from. Each line is a track: the main line is `path`; a branch
//  starts at a child the earlier tracks left out and follows, page by page, the child visited
//  most recently. Columns are steps along a line; a branch starts one column after its fork, on
//  the nearest lane above its fork that is free over its columns.
//
//  A straight run of `foldRun` or more plain pages (not a line's first or last page, not the
//  current page, not a fork) folds into one pill; Select on the pill unfolds it (`expanded`).
//  Left and Right follow a line: Left from a branch's first page goes to its fork, Right from a
//  line's last page onto a branch that forks there. Up and Down go to the line above or below:
//  to what is straight above or below if anything is, else to the nearest column. So every item
//  of a column is a press from the next, and the main line reaches every column it spans, which
//  is why every page is reachable (a test walks a jumbled tree to hold it to that). While a
//  search is on, every move goes to the nearest match in that direction.
//
//  Pure logic, so the screen (Browser/UI/TabHistoryView.swift) only draws what this lays out.
//

import Foundation

public struct TabHistoryMap: Equatable, Sendable {
    /// A line of the map: node ids in order, and the node it forks from.
    public struct Track: Equatable, Sendable {
        public var ids: [Int]
        /// The node this branch was opened from; nil for the main line and for a page with none.
        public var parent: Int?
        public var isMain: Bool
    }

    /// What one place on the map stands for: a page, or a folded run of pages.
    public struct Key: Hashable, Sendable {
        public var isPill: Bool
        /// The page, or the run's first page.
        public var first: Int

        public init(isPill: Bool, first: Int) {
            self.isPill = isPill
            self.first = first
        }

        public static func node(_ id: Int) -> Key { Key(isPill: false, first: id) }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public var key: Key
        /// The page, or the run's pages in order.
        public var ids: [Int]
        public var column: Int
        /// 0 for the main line; negative lanes sit above it.
        public var lane: Int
        /// Its track's place in `tracks`.
        public var track: Int
        /// Its place on its track.
        public var index: Int
        /// The fork a branch's first item hangs from.
        public var parent: Key?

        public var id: Key { key }
        public var isPill: Bool { key.isPill }
        public var node: Int { ids[0] }
    }

    public enum Direction: Sendable {
        case up, down, left, right
    }

    /// A day change along the main line: the column it starts at and a time on that day.
    public struct DayMark: Equatable, Sendable {
        public var column: Int
        public var date: Date
    }

    /// The shortest straight run that folds into a pill.
    public static let foldRun = 5

    public private(set) var tracks: [Track] = []
    public private(set) var items: [Item] = []
    /// The nodes a branch forks from.
    public private(set) var forks: Set<Int> = []
    private var itemIndexOfNode: [Int: Int] = [:]
    private var itemIndexOfKey: [Key: Int] = [:]

    /// Lays `tree` out. `expanded` holds the first page of each run Select unfolded; with
    /// `folding` off no run folds.
    public init(tree: NavigationTree, expanded: Set<Int> = [], folding: Bool = true) {
        tracks = Self.tracks(of: tree)
        forks = Set(tracks.compactMap(\.parent))
        let current = tree.current?.id
        var lanesUsed: [Int: [ClosedRange<Int>]] = [:]
        func fits(_ lane: Int, _ range: ClosedRange<Int>) -> Bool {
            (lanesUsed[lane] ?? []).allSatisfy { !$0.overlaps(range) }
        }
        for (trackIndex, track) in tracks.enumerated() {
            guard !track.ids.isEmpty else { continue }
            let parentItem = track.parent.flatMap { itemIndexOfNode[$0] }.map { items[$0] }
            let start = parentItem.map { $0.column + 1 } ?? 0
            // Fold the runs.
            var units: [[Int]] = []
            var run: [Int] = []
            func flush() {
                if folding, run.count >= Self.foldRun, !expanded.contains(run[0]) {
                    units.append(run)
                } else {
                    units.append(contentsOf: run.map { [$0] })
                }
                run = []
            }
            for (index, id) in track.ids.enumerated() {
                let keep = index == 0 || index == track.ids.count - 1 || id == current || forks.contains(id)
                if keep {
                    flush()
                    units.append([id])
                } else {
                    run.append(id)
                }
            }
            flush()
            let end = start + units.count - 1
            var lane = 0
            if !track.isMain {
                // Above its fork, as close to it as the lane is free from the fork's column on.
                let base = min(parentItem?.lane ?? 0, 0)
                lane = base - 1
                while !fits(lane, (start - 1)...end) { lane -= 1 }
            }
            lanesUsed[lane, default: []].append((track.isMain ? start : start - 1)...end)
            for (index, unit) in units.enumerated() {
                let key = Key(isPill: unit.count > 1, first: unit[0])
                let item = Item(
                    key: key, ids: unit, column: start + index, lane: lane, track: trackIndex, index: index,
                    parent: index == 0 ? parentItem?.key : nil)
                itemIndexOfKey[key] = items.count
                for id in unit { itemIndexOfNode[id] = items.count }
                items.append(item)
            }
        }
    }

    /// The tree as tracks: first WebKit's list, then a branch for every child the earlier tracks
    /// left out, each following the child visited most recently; then pages with no known parent
    /// and their branches. Every node is on exactly one track.
    static func tracks(of tree: NavigationTree) -> [Track] {
        var assigned = Set(tree.path)
        var tracks = [Track(ids: tree.path, parent: nil, isMain: true)]
        var childrenOf: [Int: [NavigationTree.Node]] = [:]
        for node in tree.nodes { if let parent = node.parent { childrenOf[parent, default: []].append(node) } }
        for key in childrenOf.keys {
            childrenOf[key]?.sort { $0.opened == $1.opened ? $0.id < $1.id : $0.opened < $1.opened }
        }
        func grow(_ first: NavigationTree.Node) -> [Int] {
            var ids = [first.id]
            assigned.insert(first.id)
            var cursor = first.id
            while let next = (childrenOf[cursor] ?? []).filter({ !assigned.contains($0.id) }).max(by: {
                $0.lastVisited == $1.lastVisited ? $0.id > $1.id : $0.lastVisited < $1.lastVisited
            }) {
                ids.append(next.id)
                assigned.insert(next.id)
                cursor = next.id
            }
            return ids
        }
        var index = 0
        while true {
            while index < tracks.count {
                for id in tracks[index].ids {
                    for child in childrenOf[id] ?? [] where !assigned.contains(child.id) {
                        tracks.append(Track(ids: grow(child), parent: id, isMain: false))
                    }
                }
                index += 1
            }
            // Pages with no known parent first; then anything a damaged record left in a loop.
            guard
                let root = tree.nodes.first(where: { !assigned.contains($0.id) && $0.parent == nil })
                    ?? tree.nodes.first(where: { !assigned.contains($0.id) })
            else { break }
            tracks.append(Track(ids: grow(root), parent: nil, isMain: false))
        }
        return tracks
    }

    // MARK: Finding

    public func item(_ key: Key) -> Item? { itemIndexOfKey[key].map { items[$0] } }

    /// The item that shows node `id`: the page itself, or the pill it is folded into.
    public func item(containing id: Int) -> Item? { itemIndexOfNode[id].map { items[$0] } }

    /// The items of track `index`, in order.
    public func items(onTrack index: Int) -> [Item] { items.filter { $0.track == index } }

    /// The first page of every pill that holds one of `ids`: what to unfold so they show.
    public func pills(holding ids: some Sequence<Int>) -> Set<Int> {
        Set(ids.compactMap { id in item(containing: id).flatMap { $0.isPill ? $0.node : nil } })
    }

    /// The lanes in use, lowest first; nil for an empty map.
    public var lanes: ClosedRange<Int>? {
        guard let low = items.map(\.lane).min(), let high = items.map(\.lane).max() else { return nil }
        return low...high
    }

    // MARK: Moving

    /// Where a press in `direction` takes focus from `key`; nil where there is nothing (the screen
    /// shows a bump). With `among`, only those items count, nearest first in that direction.
    public func move(from key: Key, _ direction: Direction, among: Set<Key>? = nil) -> Item? {
        guard let from = item(key) else { return nil }
        if let among { return nearest(from, direction, in: items.filter { among.contains($0.key) && $0.key != key }) }
        switch direction {
        case .left:
            if from.index > 0 { return items(onTrack: from.track).first { $0.index == from.index - 1 } }
            return from.parent.flatMap(item)
        case .right:
            if let next = items(onTrack: from.track).first(where: { $0.index == from.index + 1 }) { return next }
            // The end of a line that forks: on along the nearest branch.
            return items.filter { $0.parent == from.key }.min { abs($0.lane - from.lane) < abs($1.lane - from.lane) }
        case .up, .down:
            return nearest(from, direction, in: items)
        }
    }

    /// The item in `direction` from `from`: for Up and Down the nearest by column, then by lane;
    /// for Left and Right (searching) the nearest by lane, then by column. The first laid out wins
    /// a tie.
    private func nearest(_ from: Item, _ direction: Direction, in candidates: [Item]) -> Item? {
        let ahead = candidates.filter { item in
            switch direction {
            case .up: item.lane < from.lane
            case .down: item.lane > from.lane
            case .left: item.column < from.column
            case .right: item.column > from.column
            }
        }
        let vertical = direction == .up || direction == .down
        func distance(_ item: Item) -> (Int, Int) {
            let columns = abs(item.column - from.column)
            let lanes = abs(item.lane - from.lane)
            return vertical ? (columns, lanes) : (lanes, columns)
        }
        return ahead.min { distance($0) < distance($1) }
    }

    // MARK: Days

    /// Where the day changes along the main line, by when each page was first opened: the main
    /// line's first column, then every column whose page opened on another day than the page
    /// before it.
    public func dayMarks(in tree: NavigationTree, calendar: Calendar) -> [DayMark] {
        var marks: [DayMark] = []
        var previous: Date?
        for item in items(onTrack: 0) {
            guard let first = tree.node(item.ids[0])?.opened, let last = tree.node(item.ids.last ?? item.node)?.opened
            else { continue }
            if previous.map({ !calendar.isDate($0, inSameDayAs: first) }) ?? true {
                marks.append(DayMark(column: item.column, date: first))
            }
            previous = last
        }
        return marks
    }
}
