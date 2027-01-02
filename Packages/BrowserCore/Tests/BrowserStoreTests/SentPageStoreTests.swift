import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// The pages a phone sent live next to history in the churn suite and name pages that are in it, so
/// whatever takes a page out of history must take it off the start page too: a page deleted from
/// history that still stood on a family TV's start page would be a leak.
@MainActor @Suite struct SentPageStoreTests {
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let one = URL(string: "https://one.example/film")!
    private let two = URL(string: "https://two.example/")!

    /// Both pages visited and sent, `two` an hour later.
    private func fill(_ store: BrowserStore) {
        for (url, at) in [(one, date), (two, date + 3_600)] {
            store.recordVisit(title: url.host()!, url: url, at: at)
            store.recordSent(title: url.host()!, url: url, at: at)
        }
    }

    private func filled() -> BrowserStore {
        let store = BrowserStore.inMemory()
        fill(store)
        return store
    }

    @Test("Sent pages survive reopening the store, newest first, with the title the page set later")
    func survivesReopening() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        fill(first)
        first.updateTitle("The Film", for: one)
        first.flush()
        let reopened = BrowserStore.open(suites: folder.suites).sentPages()
        #expect(reopened.map(\.url) == [two, one])
        #expect(reopened.last?.title == "The Film")
        #expect(reopened.last?.sent == date)
    }

    @Test("A title that comes after the load reaches the shelf also when history knew it from before")
    func lateTitle() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "The Film", url: one, at: date)
        // Sent later: the load ends before the page says its title, and history keeps the one it has.
        store.recordVisit(title: "", url: one, at: date + 60)
        store.recordSent(title: "", url: one, at: date + 60)
        store.updateTitle("The Film", for: one)
        #expect(store.sentPages().map(\.title) == ["The Film"])
    }

    @Test("Clear History, and so Clear History On Exit and Clear History & Website Data, takes them")
    func clearHistory() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        fill(store)
        store.flush()
        store.clearHistory()
        #expect(store.sentPages().isEmpty)
        #expect(BrowserStore.open(suites: folder.suites).sentPages().isEmpty, "gone from the suite too")
    }

    @Test("Every way to delete a page from history takes it off the shelf and leaves the other")
    func deletedFromHistory() throws {
        let byPanel = filled()
        byPanel.removeVisit(id: try #require(byPanel.recentHistory(limit: 2).last?.id))
        #expect(byPanel.sentPages().map(\.url) == [two])

        let byPhone = filled()
        byPhone.removeVisits(ids: [try #require(byPhone.recentHistory(limit: 2).last?.id)])
        #expect(byPhone.sentPages().map(\.url) == [two])

        let bySite = filled()
        bySite.removeVisits(onSite: "one.example")
        #expect(bySite.sentPages().map(\.url) == [two])

        let since = filled()
        since.removeVisits(since: date + 60)
        #expect(since.sentPages().map(\.url) == [one])
    }

    @Test("Remove History Items takes the pages sent before its limit")
    func historyLimit() {
        let store = filled()
        store.clock = { [date] in date + 2 * 86_400 }
        #expect(store.sentPages().count == 2)
        store.historyLimit = .oneWeek
        #expect(store.sentPages().count == 2, "two days old is inside a week")
        store.historyLimit = .oneDay
        #expect(store.sentPages().isEmpty)
    }

    @Test("Remove takes one page and Remove All every page; both leave history as it is")
    func remove() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        fill(store)
        store.removeSent(try #require(store.sentPages().first))
        #expect(store.sentPages().map(\.url) == [one])
        #expect(BrowserStore.open(suites: folder.suites).sentPages().count == 1, "written at once")
        store.removeSent()
        #expect(store.sentPages().isEmpty)
        #expect(store.historyCount() == 2)
    }

    @Test("A restore that replaces history takes the pages sent here; one that merges keeps them")
    func restore() {
        let store = filled()
        store.restoreHistory(StoreWrite(clear: false, add: []))
        #expect(store.sentPages().count == 2)
        store.restoreHistory(StoreWrite(clear: true, add: []))
        #expect(store.sentPages().isEmpty)
    }

    @Test("Six ordinary addresses fit the list's share")
    func share() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        for index in 0..<SentPages.limit {
            let token = (0..<4).map { _ in UUID().uuidString }.joined(separator: "-")
            store.recordSent(
                title: "A page with a title of some length, number \(index)",
                url: URL(string: "https://site\(index).example/watch?v=\(token)")!, at: date + Double(index))
        }
        store.flush()
        #expect(BrowserStore.open(suites: folder.suites).sentPages().count == SentPages.limit)
    }
}
