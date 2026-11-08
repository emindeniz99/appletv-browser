import BrowserCore
import Foundation
import Testing

/// The owner went A → B, back to A, then to C, and wanted B back: WebKit's list drops it, the
/// tree must not. It must also follow WebKit exactly, since Back and Forward stay WebKit's.
@Suite struct NavigationTreeTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func url(_ name: String) -> URL { URL(string: "https://site.example/\(name)")! }
    private func list(_ names: [String]) -> [NavigationTree.Entry] {
        names.map { NavigationTree.Entry(url: url($0), title: $0.uppercased()) }
    }
    private func names(_ tree: NavigationTree, _ ids: [Int]) -> [String] {
        ids.compactMap { tree.node($0)?.url.lastPathComponent }
    }

    @Test("A, B, back to A, then C keeps B as a branch beside C")
    func branch() throws {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 10)
        tree.sync(list: list(["a", "b"]), current: 0, at: start + 20)
        tree.sync(list: list(["a", "c"]), current: 1, at: start + 30)
        #expect(names(tree, tree.path) == ["a", "c"])
        #expect(tree.current?.url == url("c"))
        let branches = tree.branches
        #expect(branches.count == 1)
        let b = try #require(branches.first?.rows.first?.node)
        #expect(b.url == url("b"))
        #expect(b.title == "B")
        #expect(b.opened == start + 10)
        // B and C hang off A.
        #expect(tree.node(b.parent ?? -1)?.url == url("a"))
        #expect(tree.current?.parent == b.parent)
        // Back to A was a revisit of A.
        #expect(tree.node(tree.path[0])?.revisits == [start + 20])
    }

    @Test("Choosing a page on WebKit's list steps there; one on a branch loads it and comes back as itself")
    func choose() throws {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 10)
        tree.sync(list: list(["a", "b"]), current: 0, at: start + 20)
        tree.sync(list: list(["a", "c"]), current: 1, at: start + 30)
        #expect(tree.choose(tree.path[0]) == .backForward(-1))
        let b = try #require(tree.branches.first?.rows.first?.node)
        #expect(tree.choose(b.id) == .load(url("b")))
        // WebKit adds an entry after C for B's address: it is node B again, not a copy under C.
        tree.sync(list: list(["a", "c", "b"]), current: 2, at: start + 40)
        #expect(tree.current?.id == b.id)
        #expect(tree.current?.revisits == [start + 40])
        #expect(tree.nodes.count == 3)
        #expect(tree.branches.isEmpty)
    }

    @Test("Going to the same address again from the same page is the same node")
    func sameChildAgain() {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 1)
        tree.sync(list: list(["a", "b"]), current: 0, at: start + 2)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 3)
        // A new navigation from A to B again (WebKit makes a new entry with the same address).
        tree.sync(list: list(["a"]), current: 0, at: start + 4)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 5)
        #expect(tree.nodes.count == 2)
        #expect(tree.current?.revisits.count == 2)
    }

    @Test("A page that rewrites its address keeps its node; WebKit dropping old entries keeps the rest")
    func replaceAndDrop() {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 1)
        let b = tree.current?.id
        tree.sync(list: list(["a", "b2"]), current: 1, at: start + 2)
        #expect(tree.current?.id == b)
        #expect(tree.current?.url == url("b2"))
        // WebKit's list is full and drops A from its front as C comes in.
        tree.sync(list: list(["b2", "c"]), current: 1, at: start + 3)
        #expect(names(tree, tree.path) == ["b2", "c"])
        #expect(tree.nodes.count == 3)
    }

    @Test("Pages that are not web pages are left out of the tree")
    func onlyWebPages() {
        var tree = NavigationTree()
        let entries = [
            NavigationTree.Entry(url: URL(string: "about:blank")!, title: ""),
            NavigationTree.Entry(url: url("a"), title: "A"),
        ]
        tree.sync(list: entries, current: 1, at: start)
        #expect(tree.nodes.count == 1)
        tree.sync(list: entries, current: 0, at: start + 1)
        #expect(tree.current?.url == url("a"))
    }

    @Test("At most 200 nodes: the branch visited longest ago goes, WebKit's list never does")
    func cap() {
        var tree = NavigationTree()
        tree.sync(list: list(["root"]), current: 0, at: start)
        // 300 pages opened from the root and left again, one after another.
        for index in 0..<300 {
            tree.sync(list: list(["root", "p\(index)"]), current: 1, at: start + Double(index * 2 + 1))
            tree.sync(list: list(["root", "p\(index)"]), current: 0, at: start + Double(index * 2 + 2))
        }
        #expect(tree.nodes.count == NavigationTree.maxNodes)
        #expect(tree.node(tree.path[0])?.url == url("root"))
        // The newest are kept, the oldest went.
        #expect(tree.nodes.contains { $0.url == url("p299") })
        #expect(!tree.nodes.contains { $0.url == url("p0") })
    }

    @Test("The stored tree fits its byte budget and reads back the same; damage reads back safely")
    func storage() throws {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 1)
        let data = try #require(tree.encoded())
        #expect(NavigationTree(data: data) == tree)
        // Long addresses past the budget: the oldest leaves go until it fits.
        var long = NavigationTree()
        long.sync(list: list(["root"]), current: 0, at: start)
        let padding = String(repeating: "x", count: 1_000)
        for index in 0..<150 {
            long.sync(list: list(["root", "\(padding)\(index)"]), current: 1, at: start + Double(index * 2 + 1))
            long.sync(list: list(["root", "\(padding)\(index)"]), current: 0, at: start + Double(index * 2 + 2))
        }
        let trimmed = try #require(long.encoded())
        #expect(trimmed.count <= NavigationTree.maxBytes)
        #expect(NavigationTree(data: trimmed)?.current?.url == url("root"))
        #expect(
            NavigationTree(data: Data("{\"nodes\":[],\"path\":[5],\"currentIndex\":0,\"nextID\":0}".utf8))?.current
                == nil)
        #expect(NavigationTree(data: Data("not json".utf8)) == nil)
    }

    @Test("A private tab's tree is never handed to the store")
    func privateNeverStored() {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        #expect(tree.stored(isPrivate: true) == nil)
        #expect(tree.stored(isPrivate: false) != nil)
    }

    @Test("Visit times read as today, yesterday, this week or earlier")
    func visitDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 14, minute: 32)))
        func ago(_ days: Int, hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))!
            return calendar.date(byAdding: .hour, value: hour, to: day)!
        }
        #expect(VisitDay.of(ago(0, hour: 1), now: now, calendar: calendar) == .today)
        #expect(VisitDay.of(ago(1, hour: 21), now: now, calendar: calendar) == .yesterday)
        #expect(VisitDay.of(ago(5, hour: 9), now: now, calendar: calendar) == .thisWeek)
        #expect(VisitDay.of(ago(9, hour: 9), now: now, calendar: calendar) == .earlier)
    }
}
