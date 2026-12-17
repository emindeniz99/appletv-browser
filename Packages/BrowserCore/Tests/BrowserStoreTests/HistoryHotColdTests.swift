import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)")!
}

/// History in two blobs (docs/storage.md, History: hot and cold). A visit must rewrite only the small
/// hot suite and a launch must decode only hot, yet every count, order and deletion must come out as
/// if history were one list: cold's pages are not lost, visits are not counted twice, and a merge the
/// app died in the middle of reads the same when it is done again.
@MainActor @Suite(.serialized) struct HistoryHotColdTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func visit(_ store: BrowserStore, _ pages: Range<Int>, host: (Int) -> String = { _ in "example.com" }) {
        for n in pages { store.recordVisit(title: "Page \(n)", url: page(n, host: host(n)), at: start + Double(n)) }
    }

    /// Every page, address to count, after reading cold.
    private func counts(_ store: BrowserStore) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: store.allHistory().map { ($0.url.absoluteString, $0.visitCount) })
    }

    /// A profile with `pages` pages merged into cold (each visited once) and hot keeping the newest.
    private func merged(_ folder: TestSuites, pages: Int = 300) {
        let store = BrowserStore.open(suites: folder.suites)
        visit(store, 0..<pages)
        store.flush()
        #expect(folder.churn?.data(forKey: "history") != nil, "the visits reached cold")
    }

    private func hotRows(_ folder: TestSuites) throws -> [[String: Any]] {
        let payload = try CompactBlob.decode(try #require(folder.hot?.data(forKey: "hot")), key: "hot")
        let object = try #require(try JSONSerialization.jsonObject(with: payload) as? [String: Any])
        return try #require(object["r"] as? [[String: Any]])
    }

    // MARK: Launch

    @Test("A launch decodes hot alone: visits, the newest pages and Frequently Visited never read cold")
    func launchDecodesNoCold() throws {
        let folder = TestSuites()
        merged(folder)
        let store = BrowserStore.open(suites: folder.suites)
        #expect(!store.isAllHistoryLoaded)
        store.recordVisit(title: "New", url: page(9_000))
        store.recordVisit(title: "Again", url: page(5))
        #expect(store.recentHistory(limit: 30).count == 30)
        #expect(store.recentHistory(limit: 2).map(\.title) == ["Again", "New"])
        #expect(!store.topSites(limit: 12).isEmpty)
        #expect(store.historyMatches("", limit: 8).count == 8)
        store.flush()
        #expect(store.coldDecodes == 0, "nothing at launch or since needed cold")
        #expect(store.visits.count == 52, "the 50 copies and the two visits")
    }

    @Test("Hot holds the newest pages in order, so a launch shows them before cold is read")
    func hotHoldsTheNewest() {
        let folder = TestSuites()
        merged(folder)
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.recentHistory(limit: 50).map(\.title) == (250..<300).reversed().map { "Page \($0)" })
        let all = store.allHistory()
        #expect(all.count == 300)
        #expect(all.prefix(50).map(\.title) == (250..<300).reversed().map { "Page \($0)" })
    }

    // MARK: Lazy cold

    @Test(
        "Each use that needs more than hot reads cold once; Clear History reads none",
        arguments: [
            "search", "phone page", "phone entry", "backup", "delete entry", "delete site", "delete since",
            "restore", "count", "merge",
        ])
    func eachUseReadsCold(_ use: String) throws {
        let folder = TestSuites()
        merged(folder)
        let store = BrowserStore.open(suites: folder.suites)
        let coldOnly = try #require(BrowserStore.open(suites: folder.suites).allHistory().last)
        let coldOnlyID = VisitID.uuid(coldOnly.url.normalizedForComparison)
        #expect(store.coldDecodes == 0)
        switch use {
        case "search": _ = store.historyMatches("page 1", limit: 8)
        case "phone page": store.historyPage(matching: "", offset: 60, limit: 50) { _ in }
        case "phone entry": #expect(store.visit(id: coldOnlyID)?.title == "Page 0")
        case "backup": #expect(store.allHistory().count == 300)
        case "delete entry": store.removeVisit(id: coldOnlyID)
        case "delete site": #expect(store.removeVisits(onSite: "example.com") == 300)
        case "delete since": #expect(store.removeVisits(since: start + 100) == 200)
        case "restore": store.restoreHistory(StoreWrite(clear: false, add: []))
        case "count": #expect(store.historyCount() == 300)
        case "merge":
            store.mergeAt = 60
            visit(store, 1_000..<1_020)
            store.flush()
        default: Issue.record("unknown use \(use)")
        }
        store.waitForCold("test")
        #expect(store.coldDecodes == 1, "\(use) read cold, once")
    }

    @Test("Clear History removes both blobs without reading cold, and an unfinished read of it is dropped")
    func clearReadsNoCold() {
        let folder = TestSuites()
        merged(folder)
        let store = BrowserStore.open(suites: folder.suites)
        store.loadAllHistory(reason: "test")
        store.clearHistory()
        store.flush()
        #expect(folder.churn?.data(forKey: "history") == nil)
        #expect(folder.hot?.data(forKey: "hot") == nil && folder.hot?.data(forKey: "top") == nil)
        #expect(store.recentHistory(limit: 5).isEmpty)
        #expect(BrowserStore.open(suites: folder.suites).historyCount() == 0)
    }

    @Test("The History panel's newest pages come at once; the rest arrives when cold is read, off the main actor")
    func restArrivesLater() async throws {
        let folder = TestSuites()
        merged(folder)
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.recentHistory(limit: 300).count == 50, "hot's pages, without waiting")
        var arrived = false
        store.loadAllHistory(reason: "test") { arrived = true }
        #expect(!arrived, "the decode runs in the background")
        // The rest should arrive: wait until it does, for up to a minute, which only a hang reaches.
        // A starved CI runner held tests for 30 s (2026-12-17); the 2 s this waited could fail.
        let giveUp = ContinuousClock.now + .seconds(60)
        while !arrived, ContinuousClock.now < giveUp { try await Task.sleep(for: .milliseconds(10)) }
        #expect(arrived)
        #expect(store.recentHistory(limit: 300).count == 300)
    }

    // MARK: Merging

    @Test("A merge writes every page to cold and keeps the newest 50 as copies in hot")
    func mergeKeepsFifty() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        visit(store, 0..<249)
        store.flush()
        #expect(folder.churn?.data(forKey: "history") == nil, "249 pages stay in hot")
        visit(store, 249..<250)
        store.flush()
        #expect(try hotRows(folder).count == 50)
        let coldBlob = try #require(folder.churn?.data(forKey: "history"))
        #expect(try BrowserStore.decode(coldBlob, key: "history", as: VisitRow.self).get().r.count == 250)
        #expect(try hotRows(folder).compactMap { $0["s"] as? Int }.sorted() == Array(201...250))
    }

    @Test("Two rows of one page, a copy in hot and its row in cold, read as one page with one count")
    func dedupeAtLoad() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        for _ in 0..<3 { first.recordVisit(title: "Often", url: page(1), at: start) }
        visit(first, 2..<251)
        first.flush()
        let store = BrowserStore.open(suites: folder.suites)
        let all = counts(store)
        #expect(all.count == 250, "each page once, though the newest 50 are in both blobs")
        #expect(all[page(1).absoluteString] == 3)
        #expect(all.values.reduce(0, +) == 252, "no visit counted twice")
    }

    @Test("A merge cut short after writing cold reads the same, and reads the same again, as one that finished")
    func mergeIdempotentAfterKill() throws {
        let killed = TestSuites()
        let reference = TestSuites()
        for folder in [killed, reference] { merged(folder) }
        for (folder, kill) in [(killed, true), (reference, false)] {
            let store = BrowserStore.open(suites: folder.suites)
            store.stopsAfterColdWrite = kill
            // Pages only in cold (counted as `p` rows), pages in hot, and new pages, to the merge point.
            for n in [0, 0, 10, 299, 299] { store.recordVisit(title: "Page \(n)", url: page(n), at: start) }
            visit(store, 5_000..<5_200)
            // The merge reads cold in the background; here it is read first, so the flush merges.
            store.waitForCold("test")
            store.flush()
        }
        let expected = counts(BrowserStore.open(suites: reference.suites))
        #expect(expected[page(0).absoluteString] == 3 && expected[page(299).absoluteString] == 3)
        let afterKill = BrowserStore.open(suites: killed.suites)
        #expect(afterKill.visits.count >= 250, "hot still holds every page of the cut merge")
        #expect(counts(afterKill) == expected)
        #expect(counts(BrowserStore.open(suites: killed.suites)) == expected, "read twice, the same")
        // Cold read, hot keeps only what cold lacks and the newest 50: the cut merge is done.
        afterKill.recordVisit(title: "Page 9999", url: page(9_999), at: start)
        afterKill.flush()
        var withNext = expected
        withNext[page(9_999).absoluteString] = 1
        #expect(counts(BrowserStore.open(suites: killed.suites)) == withNext)
        #expect(BrowserStore.open(suites: killed.suites).visits.count < 250, "the merge finished this time")
    }

    @Test("A merge killed before cold was written leaves hot's whole counts winning over the old cold")
    func killBeforeColdWrite() throws {
        let folder = TestSuites()
        merged(folder)
        let store = BrowserStore.open(suites: folder.suites)
        store.recordVisit(title: "Page 0", url: page(0), at: start)
        store.flush()
        // Cold was read for the merge, so the hot it writes first has the whole count; the kill
        // comes before cold: write that hot alone.
        store.waitForCold("test")
        store.writeHot(wait: true)
        #expect(try hotRows(folder).first { ($0["u"] as? String) == page(0).absoluteString }?["c"] as? Int == 2)
        #expect(counts(BrowserStore.open(suites: folder.suites))[page(0).absoluteString] == 2)
    }

    @Test("Past 5,000 pages a merge drops the lowest sequences, even with the clock set back a year")
    func trimAtMergeBySequence() {
        let folder = TestSuites()
        merged(folder, pages: BrowserStore.maxHistoryPages)
        let store = BrowserStore.open(suites: folder.suites)
        let yearAgo = start - 365 * 86_400
        for n in 0..<250 { store.recordVisit(title: "Late \(n)", url: page(20_000 + n), at: yearAgo + Double(n)) }
        store.waitForCold("test")
        store.flush()
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.historyCount() == BrowserStore.maxHistoryPages)
        #expect(reopened.recentHistory(limit: 1).first?.title == "Late 249", "newest by sequence, not by date")
        let titles = Set(reopened.allHistory().map(\.title))
        #expect(!titles.contains("Page 0") && !titles.contains("Page 249"), "the 250 visited longest ago went")
        #expect(titles.contains("Page 250") && titles.contains("Late 0"))
    }

    // MARK: Visit counts

    @Test("A page visited, merged, kept among the 50 and visited again has its whole count in hot")
    func copyVisitedAgain() throws {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        visit(first, 0..<249)
        for _ in 0..<4 { first.recordVisit(title: "Kept", url: page(500), at: start) }
        first.flush()
        let second = BrowserStore.open(suites: folder.suites)
        second.recordVisit(title: "Kept", url: page(500), at: start)
        second.flush()
        let row = try #require(try hotRows(folder).first { ($0["u"] as? String) == page(500).absoluteString })
        #expect(row["c"] as? Int == 5 && row["p"] == nil, "a copy's count is whole, and stays whole")
        #expect(second.coldDecodes == 0)
        #expect(counts(BrowserStore.open(suites: folder.suites))[page(500).absoluteString] == 5)
    }

    @Test("A page only in cold counts its visits as p across launches, added to cold's count when it is read")
    func deltaAcrossLaunches() throws {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        for _ in 0..<3 { first.recordVisit(title: "Old", url: page(7), at: start) }
        visit(first, 100..<350)
        first.flush()
        for _ in 0..<2 {
            let run = BrowserStore.open(suites: folder.suites)
            run.recordVisit(title: "", url: page(7), at: start)
            run.flush()
            #expect(run.coldDecodes == 0)
        }
        let row = try #require(try hotRows(folder).first { ($0["u"] as? String) == page(7).absoluteString })
        #expect(row["p"] as? Int == 2 && row["c"] == nil, "visits since the merge, not a whole count")
        let all = BrowserStore.open(suites: folder.suites).allHistory()
        let entry = try #require(all.first { $0.url == page(7) })
        #expect(entry.visitCount == 5)
        #expect(entry.title == "Old", "an untitled visit keeps cold's title")
        #expect(all.first?.url == page(7), "and it is the newest page")
    }

    @Test("A hot row with both a whole count and visits since the merge is not ours, and is dropped alone")
    func bothCountsDropped() throws {
        let folder = TestSuites()
        let json = """
            {"v":1,"r":[{"u":"https://example.com/a","d":1,"c":2,"p":1,"s":1},\
            {"u":"https://example.com/b","d":2,"p":1,"s":2}]}
            """
        folder.hot?.set(CompactBlob.encode(Data(json.utf8), codec: .lzfse, key: "hot"), forKey: "hot")
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.recentHistory(limit: 5).map(\.url.absoluteString) == ["https://example.com/b"])
        #expect(store.loadReport.contains("hot: 1 rows did not read"))
    }

    // MARK: Frequently Visited

    @Test("Frequently Visited from top and hot matches every page's after a merge, and follows hot between merges")
    func topSitesWithoutCold() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        // Each host's pages visited a different number of times.
        for host in 0..<20 {
            for _ in 0..<(host + 1) { first.recordVisit(title: "Host \(host)", url: page(0, host: "h\(host).example")) }
        }
        visit(first, 1..<300)
        first.flush()
        let exact = BrowserStore.open(suites: folder.suites)
        exact.waitForCold("test")
        let hot = BrowserStore.open(suites: folder.suites)
        #expect(hot.topSites(limit: 12) == exact.topSites(limit: 12), "right after a merge")
        #expect(hot.topSites(limit: 1).first?.url.host == "h19.example")
        // Between merges: a page only in top and cold rises past the first with visits counted as p.
        for _ in 0..<12 { hot.recordVisit(title: "Host 8", url: page(0, host: "h8.example")) }
        #expect(hot.topSites(limit: 1).first?.url.host == "h8.example", "9 in top and 12 since: 21")
        #expect(hot.topSites(limit: 1).first?.visitCount == 21)
        #expect(hot.coldDecodes == 0)
        hot.waitForCold("test")
        #expect(hot.topSites(limit: 12) == exactAfter(hot), "the same as every page counts")
        #expect(hot.topSites(limit: 1).first?.visitCount == 21)
    }

    private func exactAfter(_ store: BrowserStore) -> [HistoryEntry] {
        BrowserStore.ranked(store.visits, limit: 12).compactMap(\.entry)
    }

    // MARK: Damaged blobs

    @Test("A damaged cold is never written by a merge; hot keeps the run's pages")
    func damagedColdNotMerged() throws {
        let folder = TestSuites()
        merged(folder)
        var blob = try #require(folder.churn?.data(forKey: "history"))
        blob[blob.count - 1] ^= 0xFF
        folder.churn?.set(blob, forKey: "history")
        let store = BrowserStore.open(suites: folder.suites)
        store.mergeAt = 60
        visit(store, 1_000..<1_020)
        store.flush()
        store.waitForCold("test")
        store.flush()
        #expect(folder.churn?.data(forKey: "history") == blob)
        #expect(store.readOnly["history"] != nil)
        let next = BrowserStore.open(suites: folder.suites)
        #expect(next.recentHistory(limit: 1).first?.title == "Page 1019", "the run's visits are in hot")
    }

    @Test("A damaged hot is kept as it is; cold is read at open and the run's visits go to cold")
    func damagedHotKept() throws {
        let folder = TestSuites()
        merged(folder)
        let damaged = Data("WBSB damaged hot".utf8)
        folder.hot?.set(damaged, forKey: "hot")
        let store = BrowserStore.open(suites: folder.suites)
        guard case .repaired(let kept) = store.opening else {
            Issue.record("expected .repaired, got \(store.opening)")
            return
        }
        #expect(kept.contains { $0.hasPrefix("hot") })
        #expect(store.historyCount() == 300)
        store.recordVisit(title: "After", url: page(9_000))
        store.flush()
        #expect(folder.hot?.data(forKey: "hot") == damaged)
        let next = BrowserStore.open(suites: folder.suites)
        #expect(next.recentHistory(limit: 1).first?.title == "After")
        #expect(next.historyCount() == 301)
    }

    @Test("Deleting a profile's store cancels hot's pending write too")
    func cancelCoversHot() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        store.recordVisit(title: "Pending", url: page(1))
        BrowserStore.cancelWrites(churnSuite: folder.suites.churn)
        UserDefaults.standard.removePersistentDomain(forName: folder.suites.hot)
        store.recordVisit(title: "Later", url: page(2))
        store.flush()
        #expect(UserDefaults.standard.persistentDomain(forName: folder.suites.hot)?.isEmpty ?? true)
    }
}
