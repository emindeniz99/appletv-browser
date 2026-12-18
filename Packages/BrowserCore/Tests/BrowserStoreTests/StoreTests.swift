import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)/a-page-title-of-some-length")!
}

/// The store lives in UserDefaults suites, as compressed blobs. Opening it must never stop the app from
/// starting, and one blob that does not read must not take the others with it.
@MainActor @Suite struct StoreOpeningTests {

    @Test("A store with no blobs opens empty")
    func missingStoreIsCreated() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.opening == .created)
        #expect(store.session() == nil)
        #expect(store.historyCount() == 0)
    }
}

/// History moved out of UserDefaults so it can grow without a count limit; one record per page keeps it from
/// filling with duplicates, and it must stay quick to search however long it gets.
@MainActor @Suite struct HistoryStoreTests {

    @Test("Visiting a page again updates its one record instead of adding another")
    func oneRecordPerPage() {
        let store = BrowserStore.inMemory()
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        store.recordVisit(title: "First", url: URL(string: "https://www.example.com/a/")!, at: date)
        store.recordVisit(title: "", url: URL(string: "http://example.com/a")!, at: date + 60)
        let entries = store.recentHistory(limit: 10)
        #expect(entries.count == 1)
        #expect(entries.first?.visitCount == 2)
        #expect(entries.first?.title == "First")
        #expect(entries.first?.lastVisited == date + 60)
    }

    @Test("A title that arrives after the visit fills the entry, and the address bar then finds it")
    func lateTitleReachesEntry() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "", url: page(1))
        #expect(store.updateTitle("Late Title", for: page(1)))
        #expect(store.recentHistory(limit: 1).first?.title == "Late Title")
        #expect(store.historyMatches("late title", limit: 8).map(\.url) == [page(1)])
        // Nothing to change: the same title again, or a page with no entry.
        #expect(!store.updateTitle("Late Title", for: page(1)))
        #expect(!store.updateTitle("Other", for: page(2)))
        #expect(store.historyCount() == 1)
    }

    @Test("Matches come newest first, from title or address, without regard to case")
    func matchesNewestFirst() {
        let store = BrowserStore.inMemory()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        store.recordVisit(title: "Weather today", url: page(1), at: start)
        store.recordVisit(title: "Unrelated", url: page(2, host: "weather.example"), at: start + 10)
        store.recordVisit(title: "Nothing", url: page(3), at: start + 20)
        #expect(store.historyMatches("WEATHER", limit: 8).map(\.url) == [page(2, host: "weather.example"), page(1)])
        #expect(store.historyMatches("weather", limit: 1).count == 1)
    }

    @Test("Frequently Visited takes the most visited page of each host")
    func topSitesOnePerHost() {
        let store = BrowserStore.inMemory()
        for _ in 0..<3 { store.recordVisit(title: "", url: page(1, host: "a.com")) }
        for _ in 0..<5 { store.recordVisit(title: "", url: page(2, host: "a.com")) }
        for _ in 0..<4 { store.recordVisit(title: "", url: page(3, host: "b.com")) }
        #expect(store.topSites(limit: 12).map(\.url) == [page(2, host: "a.com"), page(3, host: "b.com")])
    }

    @Test("Clear History empties the store's history and leaves the session")
    func clearHistoryKeepsSession() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "", url: page(1))
        let tab = SavedSession.Tab(id: UUID(), url: page(1), title: "Tab", opened: 0)
        store.saveSession(SavedSession(tabs: [tab], selected: tab.id))
        store.clearHistory()
        #expect(store.historyCount() == 0)
        #expect(store.session()?.tabs == [tab])
    }

    /// Correctness at the cap. How fast it is depends on the machine, so nothing here asserts a duration.
    @Test("With 5,000 pages, address-bar matching and Frequently Visited return the right pages after a reopen")
    func largeHistoryAnswersCorrectly() throws {
        let folder = TestSuites()
        let filling = BrowserStore.open(suites: folder.suites)
        filling.visits = (0..<BrowserStore.maxHistoryPages).map { n in
            VisitRow(
                address: page(n, host: "example\(n % 40).com").absoluteString,
                title: "Article number \(n) about something", seconds: 800_000_000 + n, count: 1 + n % 7,
                sequence: n + 1)
        }
        filling.changed(.history)
        filling.flush()

        // A fresh launch: nothing is cached in memory.
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.historyCount() == 5_000)
        let clock = ContinuousClock()
        var matches: [HistoryEntry] = []
        var none: [HistoryEntry] = []
        var sites: [HistoryEntry] = []
        var recent: [HistoryEntry] = []
        let elapsed = [
            clock.measure { matches = store.historyMatches("number 499", limit: 8) },
            clock.measure { none = store.historyMatches("no such page", limit: 8) },
            clock.measure { sites = store.topSites(limit: 12) },
            clock.measure { recent = store.recentHistory(limit: 8) },
        ]
        print("history of 5,000 (match, none, topSites, recent): \(elapsed)")
        #expect(matches.count == 8)
        #expect(matches.first?.title == "Article number 4999 about something")
        #expect(none.isEmpty)
        #expect(sites.count == 12)
        #expect(Set(sites.compactMap(\.url.host)).count == 12, "one page per host")
        #expect(sites.allSatisfy { $0.visitCount == 7 })
        #expect(recent.count == 8)
        #expect(recent.first?.title == "Article number 4999 about something")
    }
}

/// Every normal tab is saved, however many: the session in memory has no count limit.
@MainActor @Suite struct SessionStoreTests {

    private func session(_ count: Int, selected: Int) -> SavedSession {
        let tabs = (0..<count).map { SavedSession.Tab(id: UUID(), url: page($0), title: "Tab \($0)", opened: $0) }
        return SavedSession(tabs: tabs, selected: tabs[selected].id)
    }

    @Test("Every tab comes back in tab order with the selection, past the old 500-tab limit")
    func allTabsComeBack() {
        let store = BrowserStore.inMemory()
        var saved = session(600, selected: 17)
        saved.tabs.append(SavedSession.Tab(id: UUID(), url: nil, title: "", opened: 600))
        store.saveSession(saved)
        #expect(store.session() == saved)
    }

    @Test("A later save replaces the session: closed tabs go, moved tabs keep their new place")
    func laterSaveReplaces() {
        let store = BrowserStore.inMemory()
        var saved = session(5, selected: 0)
        store.saveSession(saved)
        saved.tabs.remove(at: 2)
        saved.tabs.swapAt(0, 3)
        saved.selected = saved.tabs[1].id
        store.saveSession(saved)
        #expect(store.session() == saved)
    }

    /// Opened again after a relaunch, an app comes back to its own tab (C32) instead of a second
    /// copy; only the tab that held it may say so.
    @Test("A tab that holds a favourite's app keeps its bookmark through a relaunch; the others hold none")
    func appTabComesBack() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        var saved = session(3, selected: 2)
        let app = UUID()
        saved.tabs[1].app = app
        store.saveSession(saved)
        store.flush()
        let back = try #require(BrowserStore.open(suites: folder.suites).session())
        #expect(back.tabs.map(\.app) == [nil, app, nil])
    }

    @Test("A tab's Back and Forward list and session storage come back with it, and a save can drop them")
    func historyComesBack() {
        let store = BrowserStore.inMemory()
        var saved = session(3, selected: 1)
        saved.tabs[1].history = TabHistory(state: Data([1, 2, 3]), webKit: "622", sessionStorage: Data([9]))
        store.saveSession(saved)
        #expect(store.session() == saved)
        saved.tabs[1].history = nil
        store.saveSession(saved)
        #expect(store.session()?.tabs[1].history == nil)
    }

    @Test("A tab's history tree comes back with it, and a save can drop it (Clear History)")
    func treeComesBack() {
        let store = BrowserStore.inMemory()
        var saved = session(2, selected: 0)
        saved.tabs[0].tree = Data("tree".utf8)
        store.saveSession(saved)
        #expect(store.session()?.tabs[0].tree == Data("tree".utf8))
        saved.tabs[0].tree = nil
        store.saveSession(saved)
        #expect(store.session()?.tabs[0].tree == nil)
    }

    @Test("Clearing website data takes the tabs' session storage and leaves their history")
    func sessionStorageGoesWithWebsiteData() {
        let store = BrowserStore.inMemory()
        var saved = session(2, selected: 0)
        saved.tabs[0].history = TabHistory(state: Data([1, 2, 3]), webKit: "622", sessionStorage: Data([9]))
        store.saveSession(saved)
        store.removeTabSessionStorage()
        #expect(store.session()?.tabs[0].history == TabHistory(state: Data([1, 2, 3]), webKit: "622"))
    }
}

/// Video positions may be lost like the rest of the store, but they must not grow without end, and
/// clearing history must take them too: where a video stopped tells what was watched.
@MainActor @Suite struct PlaybackPositionStoreTests {

    @Test("A position is kept per video and replaced when the video closes again")
    func positionPerVideo() {
        let store = BrowserStore.inMemory()
        store.setPlaybackPosition(120, forKey: "a")
        store.setPlaybackPosition(300, forKey: "b")
        store.setPlaybackPosition(150, forKey: "a")
        #expect(store.playbackPosition(forKey: "a") == 150)
        #expect(store.playbackPosition(forKey: "b") == 300)
        #expect(store.playbackPositionCount() == 2)
        store.removePlaybackPosition(forKey: "a")
        #expect(store.playbackPosition(forKey: "a") == nil)
    }

    @Test("Past the cap the oldest positions go and the newest stay")
    func capKeepsNewest() {
        let store = BrowserStore.inMemory()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let total = PlaybackResume.maxEntries + 20
        for n in 0..<total {
            store.setPlaybackPosition(Double(n + 10), forKey: "v\(n)", at: start + Double(n))
        }
        #expect(store.playbackPositionCount() == PlaybackResume.maxEntries)
        #expect(store.playbackPosition(forKey: "v0") == nil)
        #expect(store.playbackPosition(forKey: "v19") == nil)
        #expect(store.playbackPosition(forKey: "v20") == 30)
        #expect(store.playbackPosition(forKey: "v\(total - 1)") == Double(total + 9))
    }

    @Test("Continue Watching lists the newest unfinished videos with a page and a length, one per page")
    func continueWatching() throws {
        let store = BrowserStore.inMemory()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let page = try #require(URL(string: "https://video.example/watch?v=AbC"))
        store.setPlaybackPosition(60, forKey: "old", page: page, title: "Old", duration: 600, at: start)
        store.setPlaybackPosition(30, forKey: "noLength", page: page, title: "Live", at: start + 1)
        store.setPlaybackPosition(40, forKey: "noPage", at: start + 2)
        let other = try #require(URL(string: "https://other.example/film"))
        store.setPlaybackPosition(1_800, forKey: "film", page: other, title: "Film", duration: 5_400, at: start + 3)
        // A later checkpoint without page or title keeps what the record has.
        store.setPlaybackPosition(90, forKey: "old", at: start + 4)
        let entries = store.continueWatching(limit: 10)
        #expect(entries.map(\.key) == ["old", "film"])
        #expect(entries.first?.page == page)
        #expect(entries.first?.title == "Old")
        #expect(entries.first?.position == 90)
        #expect(entries.last?.minutesLeft == 60)
        #expect(entries.last.map { abs($0.progress - 1.0 / 3) < 0.001 } == true)
        #expect(store.continueWatching(limit: 1).map(\.key) == ["old"])
    }

    @Test("Removing a page from Continue Watching removes all its videos, so none takes its place")
    func removeFromContinueWatching() throws {
        let store = BrowserStore.inMemory()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let page = try #require(URL(string: "https://video.example/watch?v=AbC"))
        let other = try #require(URL(string: "https://other.example/film"))
        store.setPlaybackPosition(60, forKey: "a", page: page, title: "A", duration: 600, at: start)
        store.setPlaybackPosition(70, forKey: "b", page: page, title: "B", duration: 600, at: start + 1)
        store.setPlaybackPosition(1_800, forKey: "film", page: other, title: "Film", duration: 5_400, at: start + 2)
        store.removeFromContinueWatching(page: page)
        #expect(store.continueWatching(limit: 10).map(\.key) == ["film"])
        // Watching a video on the page again brings it back.
        store.setPlaybackPosition(80, forKey: "a", page: page, title: "A", duration: 600, at: start + 3)
        #expect(store.continueWatching(limit: 10).map(\.key) == ["a", "film"])
    }

    @Test("Clear History On Exit leaves the next launch its tabs but no visits and no Continue Watching")
    func clearOnExitKeepsTabs() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "", url: page(1))
        store.setPlaybackPosition(
            120, forKey: "a", page: page(2), title: "Film", duration: 3_600, at: Date())
        let tab = SavedSession.Tab(id: UUID(), url: page(1), title: "Tab", opened: 0)
        store.saveSession(SavedSession(tabs: [tab], selected: tab.id))
        store.clearHistory()
        #expect(store.historyCount() == 0)
        #expect(store.continueWatching(limit: 5).isEmpty)
        #expect(store.session()?.tabs == [tab])
    }

    @Test("Clear History (and so Clear History & Website Data) clears the positions")
    func clearHistoryClearsPositions() {
        let store = BrowserStore.inMemory()
        store.setPlaybackPosition(120, forKey: "a")
        store.clearHistory()
        #expect(store.playbackPositionCount() == 0)
    }

    @Test(
        "The Top Shelf hears every change to Continue Watching, so it never shows a video the user removed or cleared")
    func topShelfHearsChanges() throws {
        let store = BrowserStore.inMemory()
        var changes = 0
        store.onPositionsChange = { changes += 1 }
        let page = try #require(URL(string: "https://video.example/watch?v=AbC"))
        store.setPlaybackPosition(600, forKey: "a", page: page, title: "Film", duration: 1_800)
        #expect(changes == 1)
        #expect(
            ShelfWatching.items(from: store.continueWatching(limit: ShelfWatching.maxItems)).map(\.progress) == [0.33])
        store.removeFromContinueWatching(page: page)
        #expect(changes == 2, "Remove from Continue Watching")
        store.setPlaybackPosition(700, forKey: "a", page: page, title: "Film", duration: 1_800)
        store.removePlaybackPosition(forKey: "a")
        #expect(changes == 4, "watched to the end")
        store.setPlaybackPosition(700, forKey: "a", page: page, title: "Film", duration: 1_800)
        store.clearHistory()
        #expect(changes == 6, "Clear History, Clear History & Website Data and Clear History On Exit")
        #expect(ShelfWatching.items(from: store.continueWatching(limit: ShelfWatching.maxItems)).isEmpty)
    }

    @Test("Script values stay with their owner, replace in place, and a value past the budget is refused")
    func scriptValues() {
        let store = BrowserStore.inMemory()
        #expect(store.setScriptValue("1", forKey: "count", owner: "userscript:a"))
        #expect(store.setScriptValue("2", forKey: "count", owner: "userscript:a"))
        #expect(store.setScriptValue("\"x\"", forKey: "count", owner: "extension:b"))
        #expect(store.scriptValues(owner: "userscript:a") == ["count": "2"])
        #expect(!store.setScriptValue(String(repeating: "x", count: 70_000), forKey: "big", owner: "userscript:a"))
        #expect(store.scriptValues(owner: "userscript:a").count == 1)
        store.removeScriptValue(forKey: "count", owner: "userscript:a")
        #expect(store.scriptValues(owner: "userscript:a").isEmpty)
        store.removeScriptValues(owner: "extension:b")
        #expect(store.scriptValues(owner: "extension:b").isEmpty)
    }
}

/// A subtitle delay is chosen once per video and must come back when the video opens again, in
/// the profile's store; it must not grow without end, and Clear History must take it, since it
/// tells what was watched.
@MainActor @Suite struct SubtitleDelayStoreTests {

    @Test("A delay is kept per video, replaced by a later one, and 0 removes it")
    func delayPerVideo() {
        let store = BrowserStore.inMemory()
        #expect(store.subtitleDelay(forKey: "a") == 0)
        store.setSubtitleDelay(-2, forKey: "a")
        store.setSubtitleDelay(1.5, forKey: "b")
        store.setSubtitleDelay(-2.5, forKey: "a")
        #expect(store.subtitleDelay(forKey: "a") == -2.5)
        #expect(store.subtitleDelay(forKey: "b") == 1.5)
        #expect(store.subtitleDelayCount() == 2)
        store.setSubtitleDelay(0, forKey: "a")
        #expect(store.subtitleDelay(forKey: "a") == 0)
        #expect(store.subtitleDelayCount() == 1)
    }

    @Test("A delay past the limit is stored clamped")
    func clampsOnWrite() {
        let store = BrowserStore.inMemory()
        store.setSubtitleDelay(95, forKey: "a")
        #expect(store.subtitleDelay(forKey: "a") == SubtitleDelay.limit)
    }

    @Test("Past the cap the oldest delays go and the newest stay")
    func capKeepsNewest() {
        let store = BrowserStore.inMemory()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let total = SubtitleDelay.maxEntries + 5
        for n in 0..<total {
            store.setSubtitleDelay(1, forKey: "v\(n)", at: start + Double(n))
        }
        #expect(store.subtitleDelayCount() == SubtitleDelay.maxEntries)
        #expect(store.subtitleDelay(forKey: "v4") == 0)
        #expect(store.subtitleDelay(forKey: "v5") == 1)
    }

    @Test("Clear History (and so Clear History On Exit and Clear History & Website Data) clears the delays")
    func clearHistoryClearsDelays() {
        let store = BrowserStore.inMemory()
        store.setSubtitleDelay(-2, forKey: "a")
        store.clearHistory()
        #expect(store.subtitleDelayCount() == 0)
    }

    @Test("A delay survives reopening the store")
    func survivesReopening() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.setSubtitleDelay(-2, forKey: "a")
        first.flush()
        #expect(BrowserStore.open(suites: folder.suites).subtitleDelay(forKey: "a") == -2)
    }
}
