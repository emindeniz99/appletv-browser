import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// Recent Searches live next to history in the profile's churn suite (owner, 2026-12-05), so they must
/// survive a relaunch like history and go wherever history goes: Clear History, Clear History On Exit,
/// removing the history since a time, and a backup's history section.
@MainActor @Suite struct RecentSearchStoreTests {
    private let engines = SearchEngines()
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Searches survive reopening the store, newest first; an address and a private tab add nothing")
    func survivesReopening() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.recordSearch("apple tv", engines: engines, isPrivate: false, at: date)
        first.recordSearch("example.com", engines: engines, isPrivate: false, at: date + 1)
        first.recordSearch("secret words", engines: engines, isPrivate: true, at: date + 2)
        first.recordSearch("weather", engines: engines, isPrivate: false, at: date + 3)
        first.flush()
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.recentSearches().map(\.text) == ["weather", "apple tv"])
        #expect(reopened.recentSearches().first?.searched == date + 3)
    }

    @Test("Clear History, and so Clear History On Exit and Clear History & Website Data, takes the searches")
    func clearHistoryTakesThem() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        store.recordSearch("weather", engines: engines, isPrivate: false, at: date)
        store.flush()
        store.clearHistory()
        #expect(store.recentSearches().isEmpty)
        #expect(BrowserStore.open(suites: folder.suites).recentSearches().isEmpty, "gone from the suite too")
    }

    @Test("Clear Recent Searches takes them and leaves history")
    func clearRecentSearches() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "Page", url: URL(string: "https://one.example/")!, at: date)
        store.recordSearch("weather", engines: engines, isPrivate: false, at: date)
        store.clearRecentSearches()
        #expect(store.recentSearches().isEmpty)
        #expect(store.historyCount() == 1)
    }

    @Test("Removing the history since a time takes the searches made since then and keeps older ones")
    func removeSince() {
        let store = BrowserStore.inMemory()
        store.recordSearch("old", engines: engines, isPrivate: false, at: date)
        store.recordSearch("new", engines: engines, isPrivate: false, at: date + 3_600)
        store.removeVisits(since: date + 60)
        #expect(store.recentSearches().map(\.text) == ["old"])
    }

    @Test("A backup's searches go back in unchanged, and Merge keeps the five newest of both")
    func backupRoundTrip() {
        let store = BrowserStore.inMemory()
        store.recordSearch("pasta recipe", engines: engines, isPrivate: false, at: date)
        store.recordSearch("weather", engines: engines, isPrivate: false, at: date + 1)
        let other = BrowserStore.inMemory()
        other.restoreSearches(StoreWrite(clear: true, add: store.allRecentSearches()))
        #expect(other.recentSearches() == store.recentSearches())
        for n in 0..<4 {
            other.recordSearch("mine \(n)", engines: engines, isPrivate: false, at: date + 10 + Double(n))
        }
        other.restoreSearches(StoreWrite(clear: false, add: store.allRecentSearches()))
        #expect(other.recentSearches().map(\.text) == ["mine 3", "mine 2", "mine 1", "mine 0", "weather"])
    }
}
