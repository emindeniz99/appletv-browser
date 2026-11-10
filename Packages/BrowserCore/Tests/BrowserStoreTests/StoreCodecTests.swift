import BrowserCore
import Foundation
import SwiftData
import Testing

@testable import BrowserStore

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)?q=\(n)")!
}

/// The store now lives in UserDefaults, which tvOS keeps, as compressed columns. Each model must
/// come back from a relaunch exactly as it was written, and the store must stay inside what
/// UserDefaults can hold.
@MainActor @Suite struct StoreCodecTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("History comes back from a relaunch with its ids, titles, counts and dates, past one segment")
    func historyRoundTrip() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        let count = StoreTables.visitsPerSegment + 50
        for n in 0..<count {
            store.context.insert(
                VisitRecord(
                    number: n + 1, key: page(n).normalizedForComparison, address: page(n).absoluteString,
                    title: n % 2 == 0 ? "Page \(n) · çğış" : "", lastVisited: start + Double(n), visitCount: 1 + n % 5))
        }
        try store.save()
        let before = store.recentHistory(limit: count)
        store.flush()
        #expect(shelf.store.sizes.keys.filter { $0.hasPrefix("visits.") }.count == 2, "two segments")

        let reopened = BrowserStore.open(shelf: shelf.store)
        #expect(reopened.recentHistory(limit: count) == before)
        // The id is the page's number, so the phone's Library can delete by it after a relaunch.
        let first = try #require(before.first)
        #expect(reopened.visit(id: first.id) == first)
        #expect(reopened.removeVisits(ids: [first.id]) == 1)
    }

    @Test("A new visit rewrites only the open segment, and a visit to an old page only that page's")
    func segmentsAreSealed() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        for n in 0..<(StoreTables.visitsPerSegment * 2) {
            store.context.insert(
                VisitRecord(
                    number: n + 1, key: page(n).normalizedForComparison, address: page(n).absoluteString,
                    title: "Page \(n)", lastVisited: start + Double(n), visitCount: 1))
        }
        try store.save()
        store.flush()
        let suite = UserDefaults(suiteName: shelf.store.suiteNames[0])!
        let sealed = try #require(suite.data(forKey: "visits.0"))
        let middle = try #require(suite.data(forKey: "visits.1"))
        store.recordVisit(title: "New", url: page(999_999))
        store.flush()
        #expect(suite.data(forKey: "visits.0") == sealed, "an unchanged segment is not written again")
        #expect(suite.data(forKey: "visits.1") != middle || suite.data(forKey: "visits.2") != nil)
        store.recordVisit(title: "Again", url: page(3))
        store.flush()
        #expect(suite.data(forKey: "visits.0") != sealed, "a visit to page 3 changes its segment")
    }

    @Test("Tabs come back with their order, selection, Back and Forward lists, session storage and trees")
    func sessionRoundTrip() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        let tabs = (0..<30).map { n in
            SavedSession.Tab(
                id: UUID(), url: n == 4 ? nil : page(n), title: "Tab \(n)", opened: 30 - n,
                history: n % 3 == 0
                    ? TabHistory(
                        state: Data(repeating: UInt8(n), count: 500 + n), webKit: "W\(n % 2)",
                        sessionStorage: n % 6 == 0 ? Data([1, 2, UInt8(n)]) : nil) : nil,
                tree: n % 5 == 0 ? Data("{\"n\":\(n)}".utf8) : nil)
        }
        let session = SavedSession(tabs: tabs, selected: tabs[7].id)
        store.saveSession(session)
        store.flush()
        #expect(BrowserStore.open(shelf: shelf.store).session() == session)
    }

    @Test("Positions, delays, subtitle files and script values come back from a relaunch")
    func smallModelsRoundTrip() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        store.setPlaybackPosition(
            123.456, forKey: page(1).absoluteString + "\nvideo.example/a.mp4", page: page(1), title: "Film",
            duration: 5_400.5, at: start)
        store.setSubtitleDelay(-1.5, forKey: "video-key", at: start)
        let file = SubtitleFile.Entry(name: "Film.tr.srt", cues: [SubtitleCue(start: 1, end: 2, text: "Merhaba dünya")])
        store.setSubtitleFile(file, forKey: "video-key", at: start)
        #expect(store.setScriptValue("{\"a\":1}", forKey: "k", owner: "userscript:one"))
        #expect(store.setScriptValue("\"x\"", forKey: "k2", owner: "extension:two"))
        let positions = store.allPlaybackPositions()
        store.flush()

        let reopened = BrowserStore.open(shelf: shelf.store)
        #expect(reopened.allPlaybackPositions() == positions)
        #expect(reopened.continueWatching(limit: 10).first?.title == "Film")
        #expect(reopened.subtitleDelay(forKey: "video-key") == -1.5)
        #expect(reopened.subtitleFile(forKey: "video-key") == file)
        #expect(reopened.scriptValues(owner: "userscript:one") == ["k": "{\"a\":1}"])
        #expect(reopened.scriptValues(owner: "extension:two") == ["k2": "\"x\""])
    }

    @Test("Clear History removes every history blob from the suites, so nothing of it is left to read")
    func clearRemovesBlobs() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        for n in 0..<10 { store.recordVisit(title: "Page \(n)", url: page(n), at: start + Double(n)) }
        store.setPlaybackPosition(60, forKey: "a", page: page(1), title: "Film", duration: 600, at: start)
        store.flush()
        #expect(!shelf.store.sizes.isEmpty)
        store.clearHistory()
        store.flush()
        let names = shelf.store.suiteNames.flatMap {
            UserDefaults.standard.persistentDomain(forName: $0)?.keys ?? [:].keys
        }
        #expect(!names.contains { $0.hasPrefix("visits.") || $0 == "positions" })
        #expect(BrowserStore.open(shelf: shelf.store).historyCount() == 0)
    }

    @Test("A change is written after the quiet time without a flush")
    func writesAfterQuiet() async throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        store.backend.quiet = 0.05
        store.recordVisit(title: "Later", url: page(1))
        #expect(shelf.store.sizes.isEmpty, "nothing is written at once")
        try await Task.sleep(for: .milliseconds(400))
        store.backend.waitForWrites()
        #expect(shelf.store.sizes["visits.0"] != nil)
    }

    @Test("Past its budget the store drops the oldest history first, and keeps the session")
    func trimsOldestHistory() async throws {
        let shelf = TestShelf()
        // A budget that holds the session and a part of the history: half of what is written.
        let store = BrowserStore.open(shelf: shelf.store)
        var generator = StoreBenchmark.Generator(seed: 7)
        for n in 0..<3_000 {
            let url = generator.page()
            store.context.insert(
                VisitRecord(
                    number: n + 1, key: url.normalizedForComparison, address: url.absoluteString,
                    title: generator.title(), lastVisited: start + Double(n), visitCount: 1))
        }
        try store.save()
        let tab = SavedSession.Tab(id: UUID(), url: page(1), title: "Tab", opened: 0)
        store.saveSession(SavedSession(tabs: [tab], selected: tab.id))
        store.flush()
        let full = shelf.store.storedBytes
        let allowance = full / 2
        store.budget = StoreBudget(rule: .appWide) { (StoreBudget.appWideTotal - allowance, 0) }
        store.backend.quiet = 0.01
        // Each write that is still over trims again, until the store fits.
        for _ in 0..<20 where shelf.store.storedBytes > allowance {
            store.recordVisit(title: "Newest", url: page(5_000_000))
            store.flush()
            try await Task.sleep(for: .milliseconds(30))
            store.backend.waitForWrites()
        }
        try await Task.sleep(for: .milliseconds(50))
        store.flush()
        #expect(shelf.store.storedBytes <= allowance)
        #expect(store.historyCount() < 3_000 && store.historyCount() > 500)
        #expect(store.recentHistory(limit: 1).first?.title == "Newest", "the newest page stays")
        #expect(store.session()?.tabs == [tab])
        let oldest = store.allHistory().last?.lastVisited ?? .distantFuture
        #expect(oldest > start + 100, "the oldest went first")
    }

    @Test("The app-wide rule shares what the rest of the app leaves in proportion to each store")
    func appWideAllowance() {
        let budget = StoreBudget(rule: .appWide) { (rest: 400 * 1024, otherStores: 300 * 1024) }
        // 900 KB less the 100 KB of plain suites is 800 KB for the stores; 300 KB is taken.
        #expect(budget.allowance(own: 100 * 1024) == 500 * 1024)
        // Asking for more than is left: in proportion, 600 : 300.
        let share = budget.allowance(own: 600 * 1024)
        #expect(abs(share - 800 * 1024 * 2 / 3) < 2)
        #expect(StoreBudget.perSuite.allowance(own: .max) == StoreShelf.suiteCount * StoreShelf.suiteCapacity)
    }

    @Test("A blob too large for any suite's room goes to an empty suite, and one past the limit is refused")
    func shelfPlacement() {
        let shelf = TestShelf()
        let big = Data(repeating: 1, count: 300 * 1024)
        #expect(shelf.store.write("a", big))
        #expect(shelf.store.write("b", big), "a second one goes to the next suite")
        #expect(UserDefaults.standard.persistentDomain(forName: shelf.store.suiteNames[1])?["b"] != nil)
        #expect(shelf.store.write("c", Data(repeating: 2, count: 600 * 1024)), "alone in an empty suite")
        #expect(!shelf.store.write("d", Data(repeating: 3, count: 900 * 1024)), "past the blob limit")
        #expect(shelf.store.sizes["d"] == nil)
    }
}

/// The figures docs/storage.md quotes. Durations depend on the machine and are printed, not
/// asserted; `STORE_BENCHMARK_SCALES=1,8` runs the larger profile too.
@MainActor @Suite struct StoreBenchmarkTests {
    @Test("A made-up 1x profile stores within one suite's room and loads back whole")
    func benchmark() {
        let scales = (ProcessInfo.processInfo.environment["STORE_BENCHMARK_SCALES"] ?? "1")
            .split(separator: ",").compactMap { Int($0) }
        let shelf = TestShelf("benchmark")
        for scale in scales {
            let lines = StoreBenchmark.run(
                scale: scale, shelf: shelf.store,
                sqliteFolder: FileManager.default.temporaryDirectory.appending(
                    path: "StoreBenchmark-\(UUID().uuidString)"))
            for line in lines { print("benchmark: " + line) }
            #expect(lines.contains { $0.contains("launch:") })
        }
    }
}
