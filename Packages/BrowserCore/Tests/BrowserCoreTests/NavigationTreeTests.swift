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
        #expect(tree.choose(tree.path[0]) == .backForward(-1, url: url("a")))
        let b = try #require(tree.branches.first?.rows.first?.node)
        #expect(tree.choose(b.id) == .load(url("b")))
        // WebKit adds an entry after C for B's address: it is node B again, not a copy under C.
        tree.sync(list: list(["a", "c", "b"]), current: 2, at: start + 40)
        #expect(tree.current?.id == b.id)
        #expect(tree.current?.revisits == [start + 40])
        #expect(tree.nodes.count == 3)
        #expect(tree.branches.isEmpty)
    }

    /// The tab's A, B, back to A, C: B is a branch beside C.
    private func branched() -> NavigationTree {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 10)
        tree.sync(list: list(["a", "b"]), current: 0, at: start + 20)
        tree.sync(list: list(["a", "c"]), current: 1, at: start + 30)
        return tree
    }

    private func id(_ tree: NavigationTree, _ name: String) -> Int {
        tree.nodes.first { $0.url == url(name) }?.id ?? -1
    }

    @Test("Browsing in a line, Back and Forward are WebKit's own: one step on its list, from its cache")
    func lineIsWebKit() {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 1)
        tree.sync(list: list(["a", "b", "c"]), current: 2, at: start + 2)
        #expect(tree.backTarget == id(tree, "b"))
        #expect(tree.route(to: id(tree, "b")) == .backForward(-1, url: url("b")))
        tree.sync(list: list(["a", "b", "c"]), current: 1, at: start + 3)
        #expect(tree.forwardTarget == id(tree, "c"))
        #expect(tree.route(to: id(tree, "c")) == .backForward(1, url: url("c")))
        tree.sync(list: list(["a", "b", "c"]), current: 0, at: start + 4)
        #expect(tree.backTarget == nil, "the first page has no parent: the tab falls back to WebKit's Back")
    }

    /// The owner's rule (2026-11-09): after choosing a page on another branch, Back goes to that
    /// page's parent in the tree, like HEAD~1, not to the page the choice was made from (where
    /// WebKit's own Back would go).
    @Test("After a choice on another branch, Back goes to the page's tree parent, along WebKit's list")
    func backFollowsTree() throws {
        var tree = branched()
        let b = id(tree, "b")
        #expect(tree.choose(b) == .load(url("b")))
        tree.sync(list: list(["a", "c", "b"]), current: 2, at: start + 40)
        #expect(tree.current?.id == b)
        // WebKit's own Back would go to C; the tree's goes to A, which WebKit's list holds two back.
        #expect(tree.backTarget == id(tree, "a"))
        #expect(tree.route(to: id(tree, "a")) == .backForward(-2, url: url("a")))
        tree.sync(list: list(["a", "c", "b"]), current: 0, at: start + 50)
        // Forward from A goes to the child visited last, B, not to WebKit's Forward item C.
        #expect(tree.forwardTarget == b)
        #expect(tree.route(to: b) == .backForward(2, url: url("b")))
    }

    /// C9: a single-page site pushes an entry per view, so Back walks its views one by one. Leave
    /// This Site goes to the page before the site in one step, along the same parents Back uses.
    private func entries(_ addresses: [String]) -> [NavigationTree.Entry] {
        addresses.map { NavigationTree.Entry(url: URL(string: $0)!, title: $0) }
    }

    @Test("Leave This Site skips every view a single-page site pushed, to the page before the site")
    func siteExitSkipsPushedViews() throws {
        var tree = NavigationTree()
        let visited = [
            "https://news.example/front", "https://www.video.example/", "https://www.video.example/watch?v=1",
            "https://m.video.example/watch?v=2", "https://www.video.example/watch?v=3",
        ]
        for count in 1...visited.count {
            tree.sync(list: entries(Array(visited.prefix(count))), current: count - 1, at: start + Double(count))
        }
        let exit = try #require(tree.siteExit)
        #expect(tree.node(exit.node)?.url == URL(string: "https://news.example/front"))
        #expect(exit.backs == 4, "four Backs walk the site's views; the step is one press")
        #expect(tree.route(to: exit.node) == .backForward(-4, url: URL(string: "https://news.example/front")!))
    }

    @Test(
        "No step where one Back already leaves the site, or where the tab began on the site",
        arguments: [
            ["https://news.example/", "https://video.example/"],
            ["https://video.example/", "https://video.example/a", "https://video.example/b"],
            ["https://video.example/", "https://news.example/a", "https://video.example/b"],
        ])
    func noSiteExit(addresses: [String]) {
        var tree = NavigationTree()
        for count in 1...addresses.count {
            tree.sync(list: entries(Array(addresses.prefix(count))), current: count - 1, at: start + Double(count))
        }
        #expect(tree.siteExit == nil)
    }

    @Test("The step follows Back's parents, not WebKit's list, after a page chosen on another branch")
    func siteExitFollowsTree() throws {
        var tree = NavigationTree()
        let a = "https://news.example/"
        let b = "https://video.example/b"
        let c = "https://other.example/c"
        let d = "https://video.example/d"
        tree.sync(list: entries([a]), current: 0, at: start)
        tree.sync(list: entries([a, b]), current: 1, at: start + 1)
        tree.sync(list: entries([a, b, d]), current: 2, at: start + 2)
        tree.sync(list: entries([a, b, d]), current: 0, at: start + 3)
        tree.sync(list: entries([a, c]), current: 1, at: start + 4)
        // D from Tab History: WebKit's list is A, C, D, but D's parents are B, then A.
        let dNode = try #require(tree.nodes.first { $0.url.absoluteString == d })
        #expect(tree.choose(dNode.id) == .load(URL(string: d)!))
        tree.sync(list: entries([a, c, d]), current: 2, at: start + 5)
        let exit = try #require(tree.siteExit)
        #expect(tree.node(exit.node)?.url == URL(string: a), "C is WebKit's previous entry, but Back goes to B, then A")
        #expect(exit.backs == 2)
    }

    @Test("Back to a parent WebKit's list no longer holds loads it, and it comes back as the same node")
    func backLoadsParent() throws {
        var tree = NavigationTree()
        tree.sync(list: list(["a"]), current: 0, at: start)
        tree.sync(list: list(["a", "b"]), current: 1, at: start + 1)
        tree.sync(list: list(["a", "b", "d"]), current: 2, at: start + 2)
        tree.sync(list: list(["a", "b", "d"]), current: 0, at: start + 3)
        tree.sync(list: list(["a", "c"]), current: 1, at: start + 4)
        // D is two deep on the branch A → B → D; choosing it puts it after C on WebKit's list.
        let d = id(tree, "d")
        #expect(tree.choose(d) == .load(url("d")))
        tree.sync(list: list(["a", "c", "d"]), current: 2, at: start + 5)
        let b = id(tree, "b")
        #expect(tree.backTarget == b)
        #expect(tree.choose(b) == .load(url("b")), "B is off WebKit's list: its address loads")
        tree.sync(list: list(["a", "c", "d", "b"]), current: 3, at: start + 6)
        #expect(tree.current?.id == b, "the entry that came in is node B again, not a copy under D")
        #expect(tree.nodes.count == 4)
        #expect(tree.backTarget == id(tree, "a"))
        #expect(tree.forwardTarget == d, "B's child visited last is D")
        #expect(tree.route(to: d) == .backForward(-1, url: url("d")))
    }

    @Test("Steps count WebKit's own entries, the ones that are not web pages included")
    func stepsCountWebKitList() {
        var tree = NavigationTree()
        let entries = [
            NavigationTree.Entry(url: url("a"), title: "A"),
            NavigationTree.Entry(url: URL(string: "about:blank")!, title: ""),
            NavigationTree.Entry(url: url("b"), title: "B"),
        ]
        tree.sync(list: Array(entries.prefix(1)), current: 0, at: start)
        tree.sync(list: entries, current: 2, at: start + 1)
        #expect(tree.path.count == 2)
        #expect(tree.route(to: id(tree, "a")) == .backForward(-2, url: url("a")))
    }

    @Test("Where a page is for Back and Forward")
    func relation() {
        var tree = branched()
        #expect(tree.relation(of: id(tree, "c")) == .current)
        #expect(tree.relation(of: id(tree, "a")) == .back(1))
        #expect(tree.relation(of: id(tree, "b")) == .branch)
        tree.sync(list: list(["a", "c"]), current: 0, at: start + 40)
        #expect(tree.relation(of: id(tree, "c")) == .forward(1))
    }

    @Test("Search finds pages by title or host, ignoring case and accents, the latest first")
    func search() {
        var tree = NavigationTree()
        tree.sync(list: [NavigationTree.Entry(url: url("a"), title: "Kırmızı Mercimek Çorbası")], current: 0, at: start)
        tree.sync(
            list: [
                NavigationTree.Entry(url: url("a"), title: "Kırmızı Mercimek Çorbası"),
                NavigationTree.Entry(url: URL(string: "https://www.other.example/x")!, title: "Soup again"),
            ], current: 1, at: start + 1)
        #expect(tree.matches("corbasi").count == 1, "accents and case do not matter")
        #expect(tree.matches("other.example") == [tree.path[1]], "the host counts; www. does not")
        #expect(tree.matches("o").first == tree.path[1], "the page visited last comes first")
        #expect(tree.matches("  ").isEmpty)
        #expect(tree.matches("nothing here").isEmpty)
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
