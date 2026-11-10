import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private final class Folder {
    let url = FileManager.default.temporaryDirectory.appending(path: "HistoryLibraryTests-\(UUID().uuidString)")
    var store: URL { url.appending(path: "Store/wb.store") }
    deinit { try? FileManager.default.removeItem(at: url) }
}

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)")!
}

/// History on the phone (docs/remote.md, The Library on the phone): the TV searches and pages it,
/// so the phone never holds all of it, and every delete takes what it says and nothing more, with
/// the video positions that would still tell what was watched.
@MainActor @Suite struct HistoryLibraryTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Ten visits a minute apart, page 0 the oldest.
    private func store(_ count: Int = 10, host: (Int) -> String = { _ in "example.com" }) -> BrowserStore {
        let store = BrowserStore.inMemory()
        for n in 0..<count {
            store.recordVisit(title: "Page \(n)", url: page(n, host: host(n)), at: start + Double(n * 60))
        }
        return store
    }

    @Test("Pages come newest first and follow on from each other, with or without a search")
    func pages() {
        let store = store(10)
        let first = store.historyPage(matching: "", offset: 0, limit: 4).map(\.title)
        let second = store.historyPage(matching: "", offset: 4, limit: 4).map(\.title)
        let last = store.historyPage(matching: "", offset: 8, limit: 4).map(\.title)
        #expect(first == ["Page 9", "Page 8", "Page 7", "Page 6"])
        #expect(second == ["Page 5", "Page 4", "Page 3", "Page 2"])
        #expect(last == ["Page 1", "Page 0"])
        let searched = store.historyPage(matching: "PAGE 1", offset: 0, limit: 4).map(\.title)
        #expect(searched == ["Page 1"])
        #expect(
            store.historyPage(matching: "articles/", offset: 7, limit: 4).map(\.title) == [
                "Page 2", "Page 1", "Page 0",
            ])
    }

    @Test("The page query filters, sorts and pages in the database")
    func pageQueryIsBounded() {
        let plain = BrowserStore.historyPageDescriptor(matching: " ", offset: 50, limit: 51)
        #expect(plain.fetchOffset == 50 && plain.fetchLimit == 51 && plain.predicate == nil)
        let searched = BrowserStore.historyPageDescriptor(matching: "news", offset: 100, limit: 51)
        #expect(searched.fetchOffset == 100 && searched.fetchLimit == 51)
        #expect(searched.predicate != nil, "a search must filter in the database, not in Swift")
        #expect(searched.sortBy == [SortDescriptor<VisitRecord>(\.lastVisited, order: .reverse)])
    }

    @Test("Deleting chosen entries takes those and their video positions; others stay")
    func deleteChosen() {
        let store = store(4)
        let entries = store.recentHistory(limit: 10)
        store.setPlaybackPosition(30, forKey: "example.com/articles/3\nvideo.example/a.mp4")
        store.setPlaybackPosition(40, forKey: "example.com/articles/0\nvideo.example/b.mp4")
        #expect(store.removeVisits(ids: [entries[0].id, entries[2].id, UUID()]) == 2)
        #expect(store.recentHistory(limit: 10).map(\.title) == ["Page 2", "Page 0"])
        #expect(store.playbackPosition(forKey: "example.com/articles/3\nvideo.example/a.mp4") == nil)
        #expect(store.playbackPosition(forKey: "example.com/articles/0\nvideo.example/b.mp4") == 40)
    }

    @Test("Delete All from This Site takes the site and its subdomains, not a host that only contains its name")
    func deleteSite() {
        let hosts = [
            "example.com", "www.example.com", "news.example.com", "notexample.com", "example.com.other.example",
        ]
        let store = store(hosts.count) { hosts[$0] }
        store.setPlaybackPosition(30, forKey: "news.example.com/articles/2\nvideo.example/a.mp4")
        store.setPlaybackPosition(40, forKey: "notexample.com/articles/3\nvideo.example/a.mp4")
        #expect(store.removeVisits(onSite: "Example.com") == 3)
        #expect(
            store.recentHistory(limit: 10).compactMap(\.url.host).sorted() == [
                "example.com.other.example", "notexample.com",
            ])
        #expect(store.playbackPosition(forKey: "news.example.com/articles/2\nvideo.example/a.mp4") == nil)
        #expect(store.playbackPosition(forKey: "notexample.com/articles/3\nvideo.example/a.mp4") == 40)
    }

    @Test("A range takes the pages last visited in it, and what was watched in it, and leaves older ones")
    func clearSince() {
        let store = store(10)
        store.setPlaybackPosition(30, forKey: "a", at: start)
        store.setPlaybackPosition(40, forKey: "b", at: start + 500)
        store.setSubtitleDelay(1.5, forKey: "b", at: start + 500)
        store.setSubtitleDelay(2.5, forKey: "a", at: start)
        #expect(store.removeVisits(since: start + 7 * 60) == 3)
        #expect(store.recentHistory(limit: 20).map(\.title).first == "Page 6")
        #expect(store.historyCount() == 7)
        #expect(store.playbackPosition(forKey: "a") == 30 && store.playbackPosition(forKey: "b") == nil)
        #expect(store.subtitleDelay(forKey: "a") == 2.5 && store.subtitleDelay(forKey: "b") == 0)
    }

    /// The figure the report quotes; the duration is printed, not asserted (it depends on the machine).
    @Test("With 5,000 visits a page of 50, its next page and a search answer from a store read afresh")
    func fiveThousand() throws {
        let folder = Folder()
        let filling = BrowserStore.open(at: folder.store)
        for n in 0..<5_000 {
            let url = page(n, host: "site\(n % 25).example")
            filling.context.insert(
                VisitRecord(
                    id: UUID(), key: url.normalizedForComparison, address: url.absoluteString,
                    title: "Article number \(n) about something", lastVisited: start + Double(n), visitCount: 1))
        }
        try filling.save()
        let store = BrowserStore.open(at: folder.store)
        let clock = ContinuousClock()
        var first: [HistoryEntry] = []
        var deep: [HistoryEntry] = []
        var searched: [HistoryEntry] = []
        let elapsed = [
            clock.measure { first = store.historyPage(matching: "", offset: 0, limit: 51) },
            clock.measure { deep = store.historyPage(matching: "", offset: 4_900, limit: 51) },
            clock.measure { searched = store.historyPage(matching: "site7.example", offset: 50, limit: 51) },
        ]
        print("history pages with 5,000 visits (first, offset 4,900, search from 50): \(elapsed)")
        #expect(first.count == 51 && first.first?.title == "Article number 4999 about something")
        #expect(deep.count == 51 && deep.last?.title == "Article number 49 about something")
        #expect(searched.count == 51 && searched.allSatisfy { $0.url.host == "site7.example" })
        #expect(searched.first?.title == "Article number \(4_982 - 50 * 25) about something")
    }
}
