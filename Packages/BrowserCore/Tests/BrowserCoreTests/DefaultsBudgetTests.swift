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

    @Test("A full tab strip of ordinary tabs is saved whole")
    func fullTabStripIsSaved() {
        let tabs = (0..<24).map { entry($0, urlLength: 600) }
        #expect(DefaultsBudget.trimmed(tabs, to: DefaultsBudget.session).count == 24)
    }

    @Test("History and the session together leave at least half the budget for bookmarks and settings")
    func sharesLeaveRoom() {
        #expect(DefaultsBudget.history.maxBytes + DefaultsBudget.session.maxBytes <= DefaultsBudget.total / 2)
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
