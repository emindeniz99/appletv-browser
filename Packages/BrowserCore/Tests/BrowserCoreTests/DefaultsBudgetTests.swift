import BrowserCore
import Foundation
import Testing

/// UserDefaults is the only storage tvOS keeps for us, and it has a budget near 500 KB. History and the tab
/// session grow without the user doing anything, so they must stay inside their share however long the URLs
/// get, while an ordinary amount of browsing is kept whole.
@Suite struct DefaultsBudgetTests {
    private struct Entry: Codable, Equatable {
        var id = UUID()
        var title: String
        var url: String
        var lastVisited = Date(timeIntervalSinceReferenceDate: 784_000_000)
        var visitCount = 3
    }

    private func entry(_ n: Int, urlLength: Int = 180) -> Entry {
        let path = String(repeating: "a", count: max(0, urlLength - 30))
        return Entry(title: "Page \(n) with a typical title of some length", url: "https://example.com/\(n)/\(path)")
    }

    private func bytes(_ items: [Entry]) throws -> Int { try JSONEncoder().encode(items).count }

    @Test("Trimmed items fit the byte share as the app writes them, and no more could fit")
    func fitsTheShareExactly() throws {
        let share = DefaultsBudget.Share(maxItems: 1_000, maxBytes: 10 * 1024, maxItemBytes: 2 * 1024)
        let items = (0..<200).map { entry($0) }
        let kept = DefaultsBudget.trimmed(items, to: share)
        #expect(try bytes(kept) <= share.maxBytes)
        #expect(try bytes(Array(items.prefix(kept.count + 1))) > share.maxBytes)
    }

    @Test("When history is over its share the newest visits stay and the oldest go")
    func keepsTheNewest() {
        let share = DefaultsBudget.Share(maxItems: 1_000, maxBytes: 4 * 1024, maxItemBytes: 2 * 1024)
        let newestFirst = (0..<100).map { entry($0) }
        let kept = DefaultsBudget.trimmed(newestFirst, to: share)
        #expect(!kept.isEmpty)
        #expect(kept == Array(newestFirst.prefix(kept.count)))
    }

    @Test("One huge URL is left out instead of pushing out the pages around it")
    func dropsAnOversizedItem() {
        let share = DefaultsBudget.history
        let items = [entry(0), entry(1, urlLength: 60_000), entry(2)]
        #expect(DefaultsBudget.trimmed(items, to: share) == [items[0], items[2]])
    }

    @Test("The item count is capped even when the bytes would allow more")
    func capsTheCount() {
        let share = DefaultsBudget.Share(maxItems: 3, maxBytes: 1024 * 1024, maxItemBytes: 2 * 1024)
        #expect(DefaultsBudget.trimmed((0..<10).map { entry($0) }, to: share).count == 3)
    }

    @Test("400 visits to pages with ordinary URLs are all kept")
    func ordinaryHistoryIsKeptWhole() {
        let history = (0..<400).map { entry($0, urlLength: 220) }
        #expect(DefaultsBudget.trimmed(history, to: DefaultsBudget.history).count == 400)
    }

}

/// Tabs have no count limit, so the saved session can hold more tabs than its byte share. A relaunch must then
/// bring back the tab the user was on and the tabs they opened most recently, not whichever happen to sit first
/// in the strip: a page's window and a reopened tab go next to the current tab, wherever that is.
@Suite struct SessionBudgetTests {
    /// As the app saves a tab.
    private struct Tab: Codable, Equatable {
        var id = UUID()
        var url: URL?
        var title: String
        var opened: Int?
    }

    private func tab(opened: Int, pathLength: Int = 30) -> Tab {
        let path = String(repeating: "a", count: pathLength)
        return Tab(
            url: URL(string: "https://www.example.com/news/\(opened)/\(path)"),
            title: "A typical article title, page \(opened)", opened: opened)
    }

    private func trimmed(_ tabs: [Tab], selected: Tab?, to share: DefaultsBudget.Share = DefaultsBudget.session)
        -> [Tab]
    {
        DefaultsBudget.trimmedSession(
            tabs, selected: tabs.firstIndex { $0 == selected }, opened: { $0.opened ?? 0 }, to: share)
    }

    @Test("500 typical tabs are saved whole, as many as Safari on iPhone keeps open")
    func manyTabsAreSaved() throws {
        let tabs = (0..<500).map { tab(opened: $0) }
        let size = try JSONEncoder().encode(tabs[150]).count
        #expect((150...250).contains(size))
        #expect(trimmed(tabs, selected: tabs[3]) == tabs)
    }

    @Test("Past 500 tabs the session drops the oldest, even when every tab is small")
    func keepsTheNewest500() {
        let tabs = (0..<520).map { tab(opened: $0) }
        let kept = trimmed(tabs, selected: tabs[519])
        #expect(kept.count == 500)
        #expect(kept.compactMap(\.opened).min() == 20)
    }

    @Test("Past the share the tabs opened longest ago go first, the selected tab stays, and tab order is kept")
    func dropsTheOldestKeepsTheSelected() throws {
        // 40 tabs opened one after another, then 20 windows a page in the first tab opened, each next to it.
        var tabs = (0..<40).map { tab(opened: $0, pathLength: 2_500) }
        for opened in 40..<60 { tabs.insert(tab(opened: opened, pathLength: 2_500), at: 1) }
        let selected = tabs.first { $0.opened == 1 }  // the second oldest, far down the strip
        let kept = trimmed(tabs, selected: selected)

        let dropped = tabs.filter { !kept.contains($0) }
        #expect(!dropped.isEmpty)
        #expect(try JSONEncoder().encode(kept).count <= DefaultsBudget.session.maxBytes)
        #expect(kept.contains { $0 == selected })
        let oldestKept = kept.filter { $0 != selected }.compactMap(\.opened).min() ?? .max
        let newestDropped = dropped.compactMap(\.opened).max() ?? .min
        #expect(oldestKept > newestDropped)
        #expect(kept == tabs.filter { kept.contains($0) })
    }
}

/// Bookmarks and per-site zoom grow with the user's own choices. Without a cap enough of them would push the
/// app's defaults past the budget, and tvOS could then refuse to keep settings at all.
@Suite struct ChosenDataBudgetTests {
    private struct Mark: Codable {
        var id = UUID()
        var title: String
        var url: String
        var isFavorite = true
        var dateAdded = Date(timeIntervalSinceReferenceDate: 784_000_000)
    }

    private func mark(_ n: Int, urlLength: Int = 60) -> Mark {
        Mark(
            title: "Bookmark \(n) with a typical title",
            url: "https://example.com/" + String(repeating: "b", count: urlLength))
    }

    @Test("Every share together leaves room for the settings themselves")
    func allSharesFit() {
        let shares = [
            DefaultsBudget.history, DefaultsBudget.session, DefaultsBudget.bookmarks, DefaultsBudget.siteZooms,
        ]
        #expect(shares.map(\.maxBytes).reduce(0, +) <= DefaultsBudget.total - 100 * 1024)
    }

    @Test("Ordinary bookmarks are accepted up to the count cap and refused after it, inside the byte share")
    func bookmarksStopAtTheShare() {
        var marks: [Mark] = []
        while DefaultsBudget.canAdd(mark(marks.count), to: marks, in: DefaultsBudget.bookmarks) {
            marks.insert(mark(marks.count), at: 0)
        }
        #expect(marks.count == DefaultsBudget.bookmarks.maxItems)
        #expect((try? JSONEncoder().encode(marks).count) ?? .max <= DefaultsBudget.bookmarks.maxBytes)
    }

    @Test("Long bookmarks stop at the byte share before the count")
    func longBookmarksStopAtBytes() {
        var marks: [Mark] = []
        while DefaultsBudget.canAdd(mark(marks.count, urlLength: 1_500), to: marks, in: DefaultsBudget.bookmarks) {
            marks.insert(mark(marks.count, urlLength: 1_500), at: 0)
        }
        #expect(marks.count < DefaultsBudget.bookmarks.maxItems)
        #expect((try? JSONEncoder().encode(marks).count) ?? .max <= DefaultsBudget.bookmarks.maxBytes)
    }

    @Test("A bookmark with a URL too long to keep is refused even into an empty list")
    func hugeBookmarkRefused() {
        #expect(!DefaultsBudget.canAdd(mark(0, urlLength: 5_000), to: [Mark](), in: DefaultsBudget.bookmarks))
    }

    @Test("Setting a zoom makes the site the newest; the default zoom forgets it")
    func zoomOrder() {
        var zooms = SiteZooms()
        zooms.set(1.5, for: "a.com", defaultZoom: 1)
        zooms.set(1.25, for: "b.com", defaultZoom: 1)
        zooms.set(2, for: "a.com", defaultZoom: 1)
        #expect(zooms.entries.map(\.host) == ["a.com", "b.com"])
        #expect(zooms.zoom(for: "a.com") == 2)
        zooms.set(1, for: "a.com", defaultZoom: 1)
        #expect(zooms.zoom(for: "a.com") == nil)
    }

    @Test("Past the cap a new site pushes out the one zoomed longest ago, never the new one")
    func zoomCap() {
        var zooms = SiteZooms()
        for n in 0..<(DefaultsBudget.siteZooms.maxItems + 20) {
            zooms.set(1.5, for: "site\(n).example", defaultZoom: 1)
        }
        #expect(zooms.entries.count <= DefaultsBudget.siteZooms.maxItems)
        #expect(zooms.zoom(for: "site219.example") == 1.5)
        #expect(zooms.zoom(for: "site0.example") == nil)
        #expect((try? JSONEncoder().encode(zooms.entries).count) ?? .max <= DefaultsBudget.siteZooms.maxBytes)
    }

    @Test("Zoom levels from the old dictionary format carry over")
    func legacyZooms() {
        let zooms = SiteZooms(legacy: ["b.com": 1.25, "a.com": 1.5])
        #expect(zooms.zoom(for: "a.com") == 1.5)
        #expect(zooms.zoom(for: "b.com") == 1.25)
    }
}
