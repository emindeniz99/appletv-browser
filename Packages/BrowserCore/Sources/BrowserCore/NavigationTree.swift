//
//  NavigationTree.swift
//  BrowserCore
//
//  A tab's history as a tree (owner, 2026-11-08). WebKit's back and forward list is a line:
//  A, then B, Back to A, then C drops B. The tree keeps B as a branch beside C, with when each
//  page was first opened and when it was opened again, for the Tab History screen.
//
//  WebKit stays the authority for Back and Forward. The tree follows its list: on every change
//  the tab hands the list over (`sync`), and the tree lines it up with the list it saw before.
//  The entries both share keep their nodes; new entries become nodes under the page they were
//  opened from, or the same node again when that page already has a child at that address.
//  `path` is WebKit's list as nodes, oldest first; everything else is an earlier branch.
//
//  A node's parent is the page it was first opened from. A page chosen from another branch in
//  Tab History loads its address again (`choose`), and the entry that comes in for it is that
//  node, with a revisit, rather than a copy under the current page.
//
//  Back and Forward follow the tree, as `HEAD~1` does in git (owner, 2026-11-09): Back goes to
//  the current page's parent (`backTarget`), Forward to its child visited most recently
//  (`forwardTarget`). Where WebKit's list holds that page, the tab steps there on the list
//  (`route`: `.backForward`), so the page comes from WebKit's cache; otherwise it loads its
//  address, and the entry that comes in is that node again. Browsing in a line keeps the two the
//  same: a new page's parent is the entry before it on WebKit's list. They differ only after a
//  page was chosen on another branch, where WebKit's own Back would return to the page the
//  choice was made from.
//
//  Normal tabs keep the tree with the tab session in the store, held to `maxNodes` and
//  `maxBytes` by dropping the leaves visited longest ago; private tabs keep it in memory only.
//

import Foundation

public struct NavigationTree: Codable, Equatable, Sendable {
    public struct Node: Codable, Equatable, Sendable, Identifiable {
        public var id: Int
        /// The page this one was first opened from; nil for a page with none known.
        public var parent: Int?
        public var url: URL
        public var title: String
        /// When the page was first opened.
        public var opened: Date
        /// When it was opened again (Back, Forward, a choice in Tab History), oldest first, the
        /// newest `maxRevisits` only.
        public var revisits: [Date]

        public var lastVisited: Date { revisits.last ?? opened }
    }

    /// One entry of WebKit's back and forward list.
    public struct Entry: Equatable, Sendable {
        public var url: URL
        public var title: String

        public init(url: URL, title: String) {
            self.url = url
            self.title = title
        }
    }

    /// What going to a node (Tab History, Back, Forward) does.
    public enum Choice: Equatable, Sendable {
        /// The node is on WebKit's list: go to the item this many steps from the current one
        /// (negative is back) on WebKit's own list, as Back and Forward do. The tab checks that
        /// the item there has `url` before it steps, and loads `url` when it has not.
        case backForward(Int, url: URL)
        /// The node is not on WebKit's list: load its address; it comes back as a revisit.
        case load(URL)
    }

    /// Where a node is for Back and Forward on WebKit's list.
    public enum Relation: Equatable, Sendable {
        case current
        /// This many steps back on WebKit's list.
        case back(Int)
        /// This many steps forward on WebKit's list.
        case forward(Int)
        /// Off WebKit's list: on another branch.
        case branch
    }

    /// The most nodes a tab keeps: past it the leaves visited longest ago go.
    public static let maxNodes = 200
    public static let maxRevisits = 10
    /// The most characters of a title kept.
    public static let maxTitle = 200
    /// The most an encoded tree takes in the store, as `TabHistory.maxBytes`.
    public static let maxBytes = 64 * 1024

    public private(set) var nodes: [Node] = []
    /// WebKit's back and forward list as node ids, oldest first.
    public private(set) var path: [Int] = []
    /// The current page's place in `path`.
    public private(set) var currentIndex: Int?
    /// Each `path` entry's place in WebKit's own list, which may hold entries that are not web
    /// pages; not stored, so a tree read back counts on `path` alone until the next `sync`.
    private var listIndex: [Int] = []
    private var nextID = 0
    /// A node chosen in Tab History whose address is loading; not stored.
    private var expected: Int?

    private enum CodingKeys: String, CodingKey {
        case nodes, path, currentIndex, nextID
    }

    public init() {}

    /// Two trees are the same history when what the store keeps is the same; where WebKit's list
    /// put each entry and a choice still loading are the live tab's, not the history's.
    public static func == (lhs: NavigationTree, rhs: NavigationTree) -> Bool {
        lhs.nodes == rhs.nodes && lhs.path == rhs.path && lhs.currentIndex == rhs.currentIndex
            && lhs.nextID == rhs.nextID
    }

    public var current: Node? { currentIndex.flatMap { path.indices.contains($0) ? node(path[$0]) : nil } }

    public func node(_ id: Int) -> Node? { nodes.first { $0.id == id } }

    public func children(of id: Int?) -> [Node] {
        nodes.filter { $0.parent == id }.sorted { $0.opened < $1.opened }
    }

    // MARK: Following WebKit

    /// Lines the tree up with WebKit's list `list`, whose current entry is at `current`. Entries
    /// that are not web pages (http or https) are left out.
    public mutating func sync(list: [Entry], current: Int, at now: Date) {
        let kept = list.enumerated().filter { Self.isWeb($0.element.url) }
        guard let newCurrent = kept.firstIndex(where: { $0.offset == current }) else { return }
        let entries = kept.map { Entry(url: $0.element.url, title: String($0.element.title.prefix(Self.maxTitle))) }
        let oldURLs = path.map { node($0)?.url }
        let oldCurrent = Self.node(at: currentIndex, in: path)

        // A page that rewrote its own address (`history.replaceState`, `location.replace`): the
        // same entry, so the same node with the new address.
        if entries.count == path.count, newCurrent == currentIndex,
            entries.indices.allSatisfy({ $0 == newCurrent || entries[$0].url == oldURLs[$0] }),
            entries[newCurrent].url != oldURLs[newCurrent]
        {
            update(path[newCurrent]) { $0.url = entries[newCurrent].url }
            listIndex = kept.map(\.offset)
            updateTitles(entries)
            return
        }

        // The longest run of the new list that the old one had, from the start of the new list:
        // usually from the start of the old one too; from further in when WebKit dropped the
        // oldest entries past its limit.
        func common(_ offset: Int) -> Int {
            var length = 0
            while length < entries.count, offset + length < oldURLs.count,
                entries[length].url == oldURLs[offset + length]
            {
                length += 1
            }
            return length
        }
        var best = (offset: 0, length: common(0))
        if best.length == 0 {
            for offset in oldURLs.indices.dropFirst() {
                let length = common(offset)
                if length > best.length { best = (offset, length) }
            }
        }
        var newPath = Array(path[best.offset..<(best.offset + best.length)])
        var touched = Set<Int>()
        for index in best.length..<entries.count {
            let entry = entries[index]
            // A list that shares nothing with the old one starts under the page the tab was on.
            let parent = newPath.last ?? oldCurrent
            if let expected, let chosen = node(expected), chosen.url == entry.url, !newPath.contains(expected) {
                self.expected = nil
                revisit(expected, at: now)
                touched.insert(expected)
                newPath.append(expected)
            } else if let again = children(of: parent).first(where: { $0.url == entry.url && !newPath.contains($0.id) })
            {
                revisit(again.id, at: now)
                touched.insert(again.id)
                newPath.append(again.id)
            } else {
                let id = nextID
                nextID += 1
                nodes.append(
                    Node(id: id, parent: parent, url: entry.url, title: entry.title, opened: now, revisits: []))
                touched.insert(id)
                newPath.append(id)
            }
        }
        path = newPath
        listIndex = kept.map(\.offset)
        currentIndex = newCurrent
        // Back, Forward or a jump along the list: the page is opened again.
        let nowCurrent = path[newCurrent]
        if let oldCurrent, nowCurrent != oldCurrent, !touched.contains(nowCurrent) { revisit(nowCurrent, at: now) }
        updateTitles(entries)
        trim(to: Self.maxNodes)
    }

    // MARK: Tab History

    /// What choosing `id` in Tab History, Back or Forward does. A node off WebKit's list is
    /// expected back as a revisit when its address loads.
    public mutating func choose(_ id: Int) -> Choice? {
        guard let choice = route(to: id) else { return nil }
        if case .load = choice { expected = id }
        return choice
    }

    /// The tab loads node `id`'s address after all (WebKit's list did not hold it where the tree
    /// thought): the entry that comes in is that node again.
    public mutating func expectLoad(of id: Int) {
        if node(id) != nil { expected = id }
    }

    /// How the tab gets to node `id`: along WebKit's list when the list holds it, else by loading
    /// its address. Nil for a node the tree does not have.
    public func route(to id: Int) -> Choice? {
        guard let target = node(id) else { return nil }
        if let index = path.firstIndex(of: id), let currentIndex {
            let positions = listIndex.count == path.count ? listIndex : Array(path.indices)
            return .backForward(positions[index] - positions[currentIndex], url: target.url)
        }
        return .load(target.url)
    }

    /// Back: the current page's parent in the tree. Nil when it has none (the first page the tab
    /// knows), where the tab falls back to WebKit's own Back.
    public var backTarget: Int? {
        guard let parent = current?.parent, node(parent) != nil else { return nil }
        return parent
    }

    /// Leave This Site (C9): the page before this site, for a site that pushed history of its own.
    /// A single-page site adds an entry for every view it shows (`history.pushState`), so Back walks
    /// its views one by one; this is the first page up the current page's line of parents (the
    /// pages Back goes to, `backTarget`) on another site, with the number of Backs it would take.
    /// A site is a registrable domain (`MediaRequest.site(of:)`), so `www.` and `m.` are one site.
    /// Nil when one Back already leaves the site, when nothing before it is on another site, or
    /// for a page that is not on a site.
    public var siteExit: (node: Int, backs: Int)? {
        guard let current, let site = Self.site(of: current.url) else { return nil }
        var node = current
        var backs = 0
        // Parents come before their children, so the walk ends; the bound keeps a damaged record
        // from looping.
        while backs < nodes.count, let parentID = node.parent, let parent = self.node(parentID) {
            backs += 1
            if Self.site(of: parent.url) != site { return backs >= 2 ? (parent.id, backs) : nil }
            node = parent
        }
        return nil
    }

    private static func site(of url: URL) -> String? {
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return nil }
        return MediaRequest.site(of: host)
    }

    /// Forward: the current page's child the tab visited most recently. Nil when it has none,
    /// where the tab falls back to WebKit's own Forward.
    public var forwardTarget: Int? {
        guard let current else { return nil }
        return nodes.filter { $0.parent == current.id }.max { a, b in
            a.lastVisited == b.lastVisited ? a.id < b.id : a.lastVisited < b.lastVisited
        }?.id
    }

    /// Where node `id` is for Back and Forward on WebKit's list.
    public func relation(of id: Int) -> Relation {
        guard let index = path.firstIndex(of: id), let currentIndex else { return .branch }
        if index == currentIndex { return .current }
        return index < currentIndex ? .back(currentIndex - index) : .forward(index - currentIndex)
    }

    /// The nodes whose title or host holds `query`, ignoring case and accents, the one visited
    /// most recently first. Empty for an empty query.
    public func matches(_ query: String) -> [Int] {
        let query = Self.folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty else { return [] }
        return nodes.filter { node in
            Self.folded(node.title).contains(query) || Self.folded(URLResolver.displayHost(node.url)).contains(query)
        }
        .sorted { $0.lastVisited == $1.lastVisited ? $0.id < $1.id : $0.lastVisited > $1.lastVisited }
        .map(\.id)
    }

    /// The nodes off WebKit's list, as branches: each starts at a node whose parent is on the
    /// list (or has none) and holds its descendants, depth-first, with their depth under it. The
    /// branch used most recently comes first.
    public var branches: [Branch] {
        let onPath = Set(path)
        let roots = nodes.filter { !onPath.contains($0.id) && ($0.parent.map(onPath.contains) ?? true) }
        var result: [Branch] = []
        for root in roots {
            var rows: [Branch.Row] = []
            func walk(_ node: Node, depth: Int) {
                rows.append(Branch.Row(node: node, depth: depth))
                for child in children(of: node.id) where !onPath.contains(child.id) { walk(child, depth: depth + 1) }
            }
            walk(root, depth: 0)
            result.append(Branch(from: root.parent, rows: rows))
        }
        return result.sorted { $0.lastVisited > $1.lastVisited }
    }

    public struct Branch: Equatable, Sendable {
        public struct Row: Equatable, Sendable {
            public var node: Node
            /// 0 for the branch's first page.
            public var depth: Int
        }

        /// The page on WebKit's list the branch was opened from; nil for none.
        public var from: Int?
        public var rows: [Row]

        public var lastVisited: Date { rows.map(\.node.lastVisited).max() ?? .distantPast }
    }

    // MARK: Storage

    /// The tree as the store keeps it, within `maxBytes`: the leaves visited longest ago go
    /// until it fits. Nil when even the current page's list alone does not fit.
    public func encoded(maxBytes: Int = maxBytes) -> Data? {
        var tree = self
        let encoder = JSONEncoder()
        while true {
            guard let data = try? encoder.encode(tree) else { return nil }
            if data.count <= maxBytes { return data }
            let before = tree.nodes.count
            tree.trim(to: before * 4 / 5)
            if tree.nodes.count == before { return nil }
        }
    }

    /// What the store keeps for a tab: nothing for a private tab, which leaves nothing behind;
    /// else the tree within `maxBytes`.
    public func stored(isPrivate: Bool) -> Data? {
        isPrivate ? nil : encoded()
    }

    /// A tree read back from the store; nil when it does not decode. Links to nodes that are not
    /// there are dropped, so a damaged record cannot point anywhere.
    public init?(data: Data) {
        guard var tree = try? JSONDecoder().decode(NavigationTree.self, from: data) else { return nil }
        let ids = Set(tree.nodes.map(\.id))
        tree.nodes = tree.nodes.map { node in
            var node = node
            if let parent = node.parent, !ids.contains(parent) || parent == node.id { node.parent = nil }
            node.title = String(node.title.prefix(Self.maxTitle))
            node.revisits = Array(node.revisits.suffix(Self.maxRevisits))
            return node
        }
        if !tree.path.allSatisfy(ids.contains) {
            tree.path = []
            tree.currentIndex = nil
        }
        if let index = tree.currentIndex, !tree.path.indices.contains(index) { tree.currentIndex = nil }
        tree.nextID = max(tree.nextID, (tree.nodes.map(\.id).max() ?? -1) + 1)
        self = tree
    }

    // MARK: Helpers

    /// Text as search compares it: no case, no accents, and Turkish's dotless ı as i, so "corbasi"
    /// finds "Çorbası" whichever keyboard typed it.
    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ı", with: "i")
    }

    private static func node(at index: Int?, in path: [Int]) -> Int? {
        index.flatMap { path.indices.contains($0) ? path[$0] : nil }
    }

    private mutating func update(_ id: Int, _ change: (inout Node) -> Void) {
        guard let index = nodes.firstIndex(where: { $0.id == id }) else { return }
        change(&nodes[index])
    }

    private mutating func revisit(_ id: Int, at now: Date) {
        update(id) { node in
            node.revisits.append(now)
            if node.revisits.count > Self.maxRevisits {
                node.revisits.removeFirst(node.revisits.count - Self.maxRevisits)
            }
        }
    }

    private mutating func updateTitles(_ entries: [Entry]) {
        for (index, entry) in entries.enumerated() where !entry.title.isEmpty && path.indices.contains(index) {
            update(path[index]) { if $0.title != entry.title { $0.title = entry.title } }
        }
    }

    /// Drops the leaves off WebKit's list visited longest ago until at most `limit` nodes are
    /// left. A node off the list whose children are all kept goes too when no leaf is left, its
    /// children moving up to its parent.
    private mutating func trim(to limit: Int) {
        while nodes.count > limit {
            let onPath = Set(path)
            let parents = Set(nodes.compactMap(\.parent))
            let off = nodes.filter { !onPath.contains($0.id) }
            guard
                let oldest = off.filter({ !parents.contains($0.id) }).min(by: { $0.lastVisited < $1.lastVisited })
                    ?? off.min(by: { $0.lastVisited < $1.lastVisited })
            else { return }
            for index in nodes.indices where nodes[index].parent == oldest.id { nodes[index].parent = oldest.parent }
            nodes.removeAll { $0.id == oldest.id }
            if expected == oldest.id { expected = nil }
        }
    }

    private static func isWeb(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }
}

/// When a page in Tab History was visited, as the screen words it: the time today, "yesterday"
/// and the time, the weekday within the last week, else the date.
public enum VisitDay: Equatable, Sendable {
    case today, yesterday, thisWeek, earlier

    public static func of(_ date: Date, now: Date, calendar: Calendar) -> VisitDay {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        let startOfToday = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday),
            let weekAgo = calendar.date(byAdding: .day, value: -6, to: startOfToday)
        else { return .earlier }
        if date >= yesterday && date < startOfToday { return .yesterday }
        if date >= weekAgo && date < startOfToday { return .thisWeek }
        return .earlier
    }
}
