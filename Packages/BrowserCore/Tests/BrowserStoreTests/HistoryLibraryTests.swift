import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)")!
}

extension BrowserStore {
    /// The phone's page of history as its reply gets it, once cold is read.
    fileprivate func pageNow(matching query: String, offset: Int, limit: Int) -> [HistoryEntry] {
        waitForCold("test")
        var entries: [HistoryEntry] = []
        historyPage(matching: query, offset: offset, limit: limit) { entries = $0 }
        return entries
    }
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
        let first = store.pageNow(matching: "", offset: 0, limit: 4).map(\.title)
        let second = store.pageNow(matching: "", offset: 4, limit: 4).map(\.title)
        let last = store.pageNow(matching: "", offset: 8, limit: 4).map(\.title)
        #expect(first == ["Page 9", "Page 8", "Page 7", "Page 6"])
        #expect(second == ["Page 5", "Page 4", "Page 3", "Page 2"])
        #expect(last == ["Page 1", "Page 0"])
        let searched = store.pageNow(matching: "PAGE 1", offset: 0, limit: 4).map(\.title)
        #expect(searched == ["Page 1"])
        #expect(
            store.pageNow(matching: "articles/", offset: 7, limit: 4).map(\.title) == [
                "Page 2", "Page 1", "Page 0",
            ])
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
        let folder = TestSuites()
        let filling = BrowserStore.open(suites: folder.suites)
        filling.visits = (0..<5_000).map { n in
            VisitRow(
                address: page(n, host: "site\(n % 25).example").absoluteString,
                title: "Article number \(n) about something", seconds: StoredTime.seconds(start) + n, count: 1,
                sequence: n + 1)
        }
        filling.changed(.history)
        filling.flush()
        let store = BrowserStore.open(suites: folder.suites)
        let clock = ContinuousClock()
        var first: [HistoryEntry] = []
        var deep: [HistoryEntry] = []
        var searched: [HistoryEntry] = []
        let elapsed = [
            clock.measure { first = store.pageNow(matching: "", offset: 0, limit: 51) },
            clock.measure { deep = store.pageNow(matching: "", offset: 4_900, limit: 51) },
            clock.measure { searched = store.pageNow(matching: "site7.example", offset: 50, limit: 51) },
        ]
        print("history pages with 5,000 visits (first, offset 4,900, search from 50): \(elapsed)")
        #expect(first.count == 51 && first.first?.title == "Article number 4999 about something")
        #expect(deep.count == 51 && deep.last?.title == "Article number 49 about something")
        #expect(searched.count == 51 && searched.allSatisfy { $0.url.host == "site7.example" })
        #expect(searched.first?.title == "Article number \(4_982 - 50 * 25) about something")
    }

    /// docs/bugs/2026-12-07-address-case-merges-pages.md: two articles whose addresses differ only in
    /// the case of the path are two rows of history, and a visit to one does not count for the other.
    @Test("Pages whose paths differ only in case keep their own rows; the host's case still merges")
    func pathCaseKeepsRowsApart() throws {
        let store = BrowserStore.inMemory()
        let series = try #require(URL(string: "https://en.wikipedia.org/wiki/Red_Dwarf"))
        let star = try #require(URL(string: "https://en.wikipedia.org/wiki/Red_dwarf"))
        store.recordVisit(title: "Red Dwarf (series)", url: series, at: start)
        store.recordVisit(title: "Red dwarf (star)", url: star, at: start + 60)
        store.recordVisit(
            title: "", url: try #require(URL(string: "https://EN.Wikipedia.org/wiki/Red_Dwarf")), at: start + 120)
        let rows = store.recentHistory(limit: 10)
        #expect(rows.map(\.title) == ["Red Dwarf (series)", "Red dwarf (star)"])
        #expect(rows.map(\.visitCount) == [2, 1])
    }
}
