import BrowserCore
import Foundation
import Testing

/// UserDefaults is one of the two stores tvOS keeps for us, and past 512 KB tvOS warns, past 1 MB it ends the
/// app. Whatever is written there must stay inside its share however long the URLs get, while an ordinary
/// amount is kept whole.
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

    @Test("When items are over the share the leading (newest) stay and the trailing go")
    func keepsTheNewest() {
        let share = DefaultsBudget.Share(maxItems: 1_000, maxBytes: 4 * 1024, maxItemBytes: 2 * 1024)
        let newestFirst = (0..<100).map { entry($0) }
        let kept = DefaultsBudget.trimmed(newestFirst, to: share)
        #expect(!kept.isEmpty)
        #expect(kept == Array(newestFirst.prefix(kept.count)))
    }

    @Test("One huge URL is left out instead of pushing out the pages around it")
    func dropsAnOversizedItem() {
        let share = DefaultsBudget.Share(maxItems: 400, maxBytes: 160 * 1024, maxItemBytes: 2 * 1024)
        let items = [entry(0), entry(1, urlLength: 60_000), entry(2)]
        #expect(DefaultsBudget.trimmed(items, to: share) == [items[0], items[2]])
    }

    @Test("The item count is capped even when the bytes would allow more")
    func capsTheCount() {
        let share = DefaultsBudget.Share(maxItems: 3, maxBytes: 1024 * 1024, maxItemBytes: 2 * 1024)
        #expect(DefaultsBudget.trimmed((0..<10).map { entry($0) }, to: share).count == 3)
    }
}

/// The full session lives in Caches, which tvOS may empty. A few tabs are kept in UserDefaults too, and they
/// must be the ones the user would miss: the tab they were on and the ones they opened last. Tab order cannot
/// tell which those are, since a page's window and a reopened tab go next to the current tab, wherever it is.
@Suite struct FallbackSessionTests {
    private func tab(opened: Int, pathLength: Int = 30) -> SavedSession.Tab {
        let path = String(repeating: "a", count: pathLength)
        return SavedSession.Tab(
            id: UUID(), url: URL(string: "https://www.example.com/news/\(opened)/\(path)"),
            title: "A typical article title, page \(opened)", opened: opened)
    }

    @Test("The selected tab and the 20 opened most recently are kept, in tab order")
    func keepsSelectedAndNewest20() throws {
        // 30 tabs opened one after another, then 10 windows a page in the first tab opened, each next to it.
        var tabs = (0..<30).map { tab(opened: $0) }
        for opened in 30..<40 { tabs.insert(tab(opened: opened), at: 1) }
        let selected = tabs.first { $0.opened == 3 }!  // old, far down the strip
        let fallback = FallbackSession(SavedSession(tabs: tabs, selected: selected.id))

        let kept = tabs.filter { tab in fallback.tabs.contains { $0.url == tab.url } }
        #expect(fallback.tabs.count == 21)
        #expect(Set(kept.compactMap(\.opened)) == Set([3] + Array(20..<40)))
        #expect(fallback.tabs.map(\.url) == kept.map(\.url))
        #expect(fallback.selected.map { fallback.tabs[$0].url } == selected.url)
        #expect(try JSONEncoder().encode(fallback.tabs).count <= DefaultsBudget.fallbackSession.maxBytes)
    }

    @Test("Only the address and title are written")
    func addressAndTitleOnly() throws {
        let fallback = FallbackSession(SavedSession(tabs: [tab(opened: 0)], selected: nil))
        let json = try #require(String(data: try JSONEncoder().encode(fallback.tabs), encoding: .utf8))
        #expect(!json.contains("id"))
        #expect(!json.contains("opened"))
    }

    @Test("Long URLs stop at the byte share, and the selected tab is the one that stays")
    func longTabsStopAtBytes() throws {
        let tabs = (0..<21).map { tab(opened: $0, pathLength: 2_500) }
        let fallback = FallbackSession(SavedSession(tabs: tabs, selected: tabs[0].id))
        #expect(fallback.tabs.count < 21)
        #expect(fallback.tabs.first?.url == tabs[0].url)
        #expect(fallback.selected == 0)
        #expect(try JSONEncoder().encode(fallback.tabs).count <= DefaultsBudget.fallbackSession.maxBytes)
    }

    @Test("Restoring gives the kept tabs in order with the same tab selected")
    func restores() {
        let tabs = (0..<5).map { tab(opened: $0) }
        let restored = FallbackSession(SavedSession(tabs: tabs, selected: tabs[3].id)).session
        #expect(restored.tabs.map(\.url) == tabs.map(\.url))
        #expect(restored.tabs.map(\.title) == tabs.map(\.title))
        #expect(restored.selected == restored.tabs[3].id)
    }

    @Test("A session saved before tabs had `opened` takes tab order for it")
    func legacyTabsWithoutOpened() {
        let tabs = (0..<30).map {
            SavedSession.Tab(id: UUID(), url: URL(string: "https://e.com/\($0)"), title: "", opened: nil)
        }
        let fallback = FallbackSession(SavedSession(tabs: tabs, selected: nil))
        #expect(fallback.tabs.map(\.url) == tabs.suffix(21).map(\.url))
    }
}

/// Bookmarks and per-site zoom grow with the user's own choices. Without a cap enough of them would push the
/// app's defaults past 512 KB, and at 1 MB tvOS ends the app.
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

    /// tvOS warns at 512 KB and ends the app at 1 MB. 436 KB leaves 76 KB for a key someone forgot
    /// to budget; it was 400 KB until My Filters and the lists added by address (2026-11-10).
    @Test("Every share together leaves room for the settings, and the whole stays at 436 KB, far below 512 KB")
    func allSharesFit() {
        #expect(DefaultsBudget.total <= 436 * 1024)
        #expect(
            DefaultsBudget.shares.map(\.maxBytes).reduce(0, +) + DefaultsBudget.settingsRoom <= DefaultsBudget.total)
        // The settings take about 1 KB; the room was 32 KB, then 16, then 13 for the paired phones,
        // then 10 for the search engines.
        #expect(DefaultsBudget.settingsRoom >= 10 * 1024)
    }

    /// Bookmarks are stored compressed, and the share counts them as stored, so it holds far more
    /// than the 1,500 of the plain JSON share it replaced.
    @Test("10,000 typical bookmarks fit, and the share counts exactly what is stored")
    func tenThousandBookmarks() throws {
        let marks = (0..<10_000).map {
            BackupBookmark(
                title: "Bookmark \($0) with a typical title", url: URL(string: TestText.typicalURL($0))!,
                isFavorite: $0 % 10 == 0,
                dateAdded: Date(timeIntervalSinceReferenceDate: 784_000_000 + Double($0 * 3_600)))
        }
        #expect(DefaultsBudget.fits(marks, in: DefaultsBudget.bookmarks))
        let measured = ListJSON.measuredSize(marks)
        // As the keep suite stores it: the rows sealed with LZMA (the key changes only the checksum).
        let stored = CompactBlob.encode(
            try #require(BookmarkRows.encode(marks)), codec: .lzma, key: "library.bookmarks"
        )
        .count
        print(
            "10,000 typical bookmarks: \(stored / 1024) KB stored of the share's \(DefaultsBudget.bookmarks.maxBytes / 1024) KB"
        )
        #expect(stored == measured)
    }

    @Test("Ordinary bookmarks are accepted up to the count cap and refused after it, inside the byte share")
    func bookmarksStopAtTheShare() {
        let candidates = (0..<(DefaultsBudget.bookmarks.maxItems + 100)).map {
            Mark(title: "Bookmark \($0) with a typical title", url: TestText.typicalURL($0))
        }
        let (marks, added) = DefaultsBudget.appending(candidates, to: [], in: DefaultsBudget.bookmarks)
        #expect(added.count == DefaultsBudget.bookmarks.maxItems)
        #expect(ListJSON.measuredSize(marks) <= DefaultsBudget.bookmarks.maxBytes)
        #expect(!DefaultsBudget.canAdd(mark(0), to: marks, in: DefaultsBudget.bookmarks))
    }

    @Test("Bookmarks that do not compress stop at the byte share before the count")
    func longBookmarksStopAtBytes() {
        let candidates = (0..<600).map {
            Mark(title: "Bookmark \($0)", url: "https://example.com/" + TestText.random(1_000, seed: $0))
        }
        let (marks, added) = DefaultsBudget.appending(candidates, to: [], in: DefaultsBudget.bookmarks)
        #expect(added.count < candidates.count && !added.isEmpty)
        #expect(ListJSON.measuredSize(marks) <= DefaultsBudget.bookmarks.maxBytes)
        let next = candidates[added.count]
        #expect(!DefaultsBudget.canAdd(next, to: marks, in: DefaultsBudget.bookmarks), "the next one is refused")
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
