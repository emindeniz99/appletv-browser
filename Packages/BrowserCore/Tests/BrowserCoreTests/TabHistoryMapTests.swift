import BrowserCore
import Foundation
import Testing

/// Tab History's tree map (owner, 2026-11-09, direction B): the owner's complaint was that the old
/// list took too many presses to reach a page. These hold the map to what makes it quick: focus
/// starts on the current page, Left and Right follow a line, Up and Down reach the nearest line,
/// long runs fold so a line stays short, and no page is ever out of reach.
@Suite struct TabHistoryMapTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func url(_ name: String) -> URL { URL(string: "https://site.example/\(name)")! }
    private func entries(_ names: [String]) -> [NavigationTree.Entry] {
        names.map { NavigationTree.Entry(url: url($0), title: $0.uppercased()) }
    }
    private func id(_ tree: NavigationTree, _ name: String) -> Int {
        tree.nodes.first { $0.url == url(name) }?.id ?? -1
    }

    /// Walks a tab through `steps`: a name opens that page after the current one, "<" is Back.
    private func walk(_ steps: [String], from time: Date? = nil) -> NavigationTree {
        var tree = NavigationTree()
        var list: [String] = []
        var current = -1
        var clock = time ?? start
        for step in steps {
            if step == "<" {
                current -= 1
            } else {
                list = Array(list.prefix(current + 1)) + [step]
                current = list.count - 1
            }
            clock += 60
            tree.sync(list: entries(list), current: current, at: clock)
        }
        return tree
    }

    private func names(_ tree: NavigationTree, _ ids: [Int]) -> [String] {
        ids.compactMap { tree.node($0)?.url.lastPathComponent }
    }

    @Test("WebKit's list is the main line; a branch sits above the page it was opened from")
    func lanes() throws {
        // a, b, Back, c, d: b is a branch off a, beside c.
        let tree = walk(["a", "b", "<", "c", "d"])
        let map = TabHistoryMap(tree: tree)
        #expect(map.tracks.count == 2)
        #expect(names(tree, map.tracks[0].ids) == ["a", "c", "d"])
        #expect(names(tree, map.tracks[1].ids) == ["b"])
        #expect(map.tracks[1].parent == id(tree, "a"))
        let b = try #require(map.item(containing: id(tree, "b")))
        let c = try #require(map.item(containing: id(tree, "c")))
        #expect(b.lane == -1, "branches sit above the main line")
        #expect(b.column == c.column, "a branch starts one column after its fork")
        #expect(map.forks == [id(tree, "a")])
    }

    @Test("A branch follows the child visited last; branches that would overlap take separate lanes")
    func branchesStack() throws {
        // a → b → x (left), b → y (visited later); a → c (main). Then a → e.
        let tree = walk(["a", "b", "x", "<", "y", "<", "<", "c", "<", "e"])
        let map = TabHistoryMap(tree: tree)
        #expect(names(tree, map.tracks[0].ids) == ["a", "e"])
        let branchB = try #require(map.tracks.first { $0.ids.first == id(tree, "b") })
        #expect(names(tree, branchB.ids) == ["b", "y"], "the branch goes on through the child visited last")
        let x = try #require(map.item(containing: id(tree, "x")))
        let b = try #require(map.item(containing: id(tree, "b")))
        let c = try #require(map.item(containing: id(tree, "c")))
        #expect(x.lane < b.lane, "x forks off the b line, so it sits above it")
        #expect(c.lane != b.lane, "two branches off a over the same columns do not share a lane")
    }

    @Test("A straight run of five plain pages folds into a pill; four, the current page and forks do not")
    func pills() throws {
        let tree = walk(["a", "b", "c", "d", "e", "f", "g"])
        let map = TabHistoryMap(tree: tree)
        // a (first) and g (last, current) stay; b to f fold.
        let pill = try #require(map.items.first { $0.isPill })
        #expect(names(tree, pill.ids) == ["b", "c", "d", "e", "f"])
        #expect(map.items.count == 3)
        // Unfolded by Select.
        let open = TabHistoryMap(tree: tree, expanded: [pill.node])
        #expect(open.items.count == 7 && !open.items.contains { $0.isPill })
        // Four plain pages stay as they are.
        #expect(!TabHistoryMap(tree: walk(["a", "b", "c", "d", "e", "f"])).items.contains { $0.isPill })
        // The current page in the middle of a run splits it: b-d and f-h are too short to fold.
        var back = walk(["a", "b", "c", "d", "e", "f", "g", "h", "i"])
        back.sync(list: entries(["a", "b", "c", "d", "e", "f", "g", "h", "i"]), current: 4, at: start + 9_000)
        #expect(!TabHistoryMap(tree: back).items.contains { $0.isPill })
    }

    @Test("Left and Right follow a line; Left from a branch's first page goes to its fork")
    func leftRight() throws {
        let tree = walk(["a", "b", "<", "c", "d"])
        let map = TabHistoryMap(tree: tree)
        let d = TabHistoryMap.Key.node(id(tree, "d"))
        let c = try #require(map.move(from: d, .left))
        #expect(c.node == id(tree, "c"))
        #expect(map.move(from: c.key, .left)?.node == id(tree, "a"))
        #expect(map.move(from: .node(id(tree, "a")), .left) == nil, "nothing before the first page")
        #expect(map.move(from: d, .right) == nil, "nothing after the last page")
        #expect(map.move(from: .node(id(tree, "b")), .left)?.node == id(tree, "a"), "the branch's fork")
        #expect(map.move(from: .node(id(tree, "b")), .right) == nil)
        // At the end of the main line, Right goes on along a branch that forks there.
        let forked = walk(["a", "b"])
        var lastIsFork = forked
        lastIsFork.sync(list: entries(["a"]), current: 0, at: start + 9_000)
        #expect(lastIsFork.path.count == 1, "WebKit dropped b: a is the main line's last page and forks to b")
        #expect(
            TabHistoryMap(tree: lastIsFork).move(from: .node(id(lastIsFork, "a")), .right)?.node == id(lastIsFork, "b"))
    }

    @Test("Up and Down go to what is straight above or below, else to the nearest column")
    func upDown() throws {
        let tree = walk(["a", "b", "<", "c", "d"])
        let map = TabHistoryMap(tree: tree)
        #expect(map.move(from: .node(id(tree, "d")), .up)?.node == id(tree, "b"))
        #expect(map.move(from: .node(id(tree, "b")), .down)?.node == id(tree, "c"), "c is under b")
        #expect(map.move(from: .node(id(tree, "d")), .down) == nil)
        #expect(map.move(from: .node(id(tree, "b")), .up) == nil)
    }

    @Test("From the current page, a page on the branch above is one or two presses away")
    func fewPresses() throws {
        // A cooking site: home → recipes → soup, Back twice; home → videos → kitchen.
        let tree = walk(["home", "recipes", "soup", "<", "<", "videos", "kitchen"])
        let map = TabHistoryMap(tree: tree)
        let kitchen = TabHistoryMap.Key.node(id(tree, "kitchen"))
        let soup = try #require(map.move(from: kitchen, .up))
        #expect(soup.node == id(tree, "soup"), "Up lands on the same column of the line above")
        #expect(map.move(from: soup.key, .left)?.node == id(tree, "recipes"))
    }

    @Test("Every page is on the map once, and every place is reachable from the current page")
    func everythingReachable() throws {
        // A deterministic jumble of 120 steps: new pages and Backs.
        var generator = 0x2545_F491_4F6C_DD1D as UInt64
        func next(_ bound: Int) -> Int {
            generator ^= generator << 13
            generator ^= generator >> 7
            generator ^= generator << 17
            return Int(generator % UInt64(bound))
        }
        var steps: [String] = []
        var depth = 0
        for index in 0..<120 {
            if depth > 1, next(3) == 0 {
                steps.append("<")
                depth -= 1
            } else {
                steps.append("p\(index)")
                depth += 1
            }
        }
        let tree = walk(steps)
        let map = TabHistoryMap(tree: tree)
        let shown = map.items.flatMap(\.ids)
        #expect(shown.count == tree.nodes.count && Set(shown) == Set(tree.nodes.map(\.id)))
        let current = try #require(tree.current)
        let first = try #require(map.item(containing: current.id))
        #expect(!first.isPill, "focus starts on the current page itself")
        var seen: Set<TabHistoryMap.Key> = [first.key]
        var queue = [first.key]
        while let key = queue.popLast() {
            for direction in [TabHistoryMap.Direction.up, .down, .left, .right] {
                if let item = map.move(from: key, direction), seen.insert(item.key).inserted { queue.append(item.key) }
            }
        }
        #expect(seen.count == map.items.count)
    }

    @Test("While searching, every move goes to the nearest match in that direction")
    func searchMoves() throws {
        let tree = walk(["a", "b", "<", "c", "d", "e"])
        let map = TabHistoryMap(tree: tree)
        let matches: Set<TabHistoryMap.Key> = [.node(id(tree, "a")), .node(id(tree, "b"))]
        let e = TabHistoryMap.Key.node(id(tree, "e"))
        #expect(map.move(from: e, .left, among: matches)?.node == id(tree, "a"), "skips c and d")
        #expect(map.move(from: e, .up, among: matches)?.node == id(tree, "b"))
        #expect(map.move(from: e, .right, among: matches) == nil)
        // A match folded into a pill is unfolded so it shows.
        let long = walk(["a", "b", "c", "d", "e", "f", "g"])
        let folded = TabHistoryMap(tree: long)
        #expect(folded.pills(holding: [id(long, "d")]) == [id(long, "b")])
        #expect(folded.pills(holding: [id(long, "a")]).isEmpty)
    }

    @Test("A day mark where the main line's pages change day")
    func dayMarks() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        let evening = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 23)))
        // Each step is a minute: a at 23:01, b and c on the 7th, then the 8th from 00:00.
        let tree = walk(["a", "b", "c"] + (0..<70).map { "n\($0)" }, from: evening)
        let map = TabHistoryMap(tree: tree, folding: false)
        let marks = map.dayMarks(in: tree, calendar: calendar)
        #expect(marks.count == 2)
        #expect(marks.first?.column == 0)
        let second = try #require(marks.last)
        #expect(calendar.component(.day, from: second.date) == 8)
        #expect(tree.node(map.items[second.column].node).map { calendar.component(.day, from: $0.opened) } == 8)
        #expect(tree.node(map.items[second.column - 1].node).map { calendar.component(.day, from: $0.opened) } == 7)
    }
}
