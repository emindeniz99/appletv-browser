import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)")!
}

/// What the churn and add-on data suites hold must read in every later build, and what a build cannot
/// read must survive it untouched: an older build that met a newer history blob, skipped it, and then
/// saved the visits of one run would have written over all the rest (the bug the review found in the
/// SwiftData store).
@MainActor @Suite(.serialized) struct StoreIntegrityTests {

    private static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")

    /// The values the golden blobs were written with.
    private static let goldenPages = [
        (url: "https://example.com/a", title: "Page A", seconds: 800_000_000, count: 3),
        (url: "https://news.example/b?x=1", title: "Nachrichten über ğ", seconds: 800_000_100, count: 1),
    ]
    private static let goldenTab = UUID(uuidString: "6E1C9E1A-2D0B-4C64-9A7E-0B1C2D3E4F50")!
    private static let goldenOther = UUID(uuidString: "0A1B2C3D-4E5F-4061-8293-A4B5C6D7E8F9")!

    private func fillGolden(_ store: BrowserStore) {
        for item in Self.goldenPages {
            for _ in 0..<item.count {
                store.recordVisit(
                    title: item.title, url: URL(string: item.url)!, at: StoredTime.date(item.seconds))
            }
        }
        store.saveSession(
            SavedSession(
                tabs: [
                    SavedSession.Tab(
                        id: Self.goldenTab, url: URL(string: "https://example.com/a"), title: "Page A", opened: 4,
                        history: TabHistory(state: Data([1, 2, 3]), webKit: "622", sessionStorage: Data([9])),
                        tree: Data("tree".utf8)),
                    SavedSession.Tab(id: Self.goldenOther, url: nil, title: "", opened: 5),
                ],
                selected: Self.goldenTab))
        store.setPlaybackPosition(
            125.5, forKey: "example.com/watch\nvideo.example/a.mp4", page: URL(string: "https://example.com/watch"),
            title: "A Film", duration: 5_400, at: StoredTime.date(800_000_200))
        store.setSubtitleDelay(-1.5, forKey: "example.com/watch\nvideo.example/a.mp4", at: StoredTime.date(800_000_300))
        store.setSubtitleFile(
            SubtitleFile.Entry(name: "Film.tr.srt", cues: [SubtitleCue(start: 1, end: 2.5, text: "Merhaba")]),
            forKey: "example.com/watch\nvideo.example/a.mp4", at: StoredTime.date(800_000_400))
        store.setScriptValue("{\"count\":2}", forKey: "state", owner: "userscript:abc")
    }

    /// Writes the golden blobs of history in hot and cold. Only for a deliberate format change: the
    /// files are the record of what earlier builds wrote, and every later build must read them. The
    /// first plain store's `churn-v1` and `addondata-v1` are never written again.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["WB_WRITE_GOLDEN"] == "1"))
    func writeGolden() throws {
        let folder = TestSuites()
        // A merged at 2 pages, keeping one copy (B); then a visit to A, only in cold, as a `p` row.
        let first = BrowserStore.open(suites: folder.suites)
        first.mergeAt = 2
        fillGolden(first)
        first.flush()
        let second = BrowserStore.open(suites: folder.suites)
        second.recordVisit(
            title: "Page A", url: URL(string: Self.goldenPages[0].url)!, at: StoredTime.date(800_000_500))
        second.flush()
        try FileManager.default.createDirectory(at: Self.fixtures, withIntermediateDirectories: true)
        for (name, suite) in [("churn-hot-v1", folder.suites.churn), ("hot-v1", folder.suites.hot)] {
            let domain = UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
            let data = try PropertyListSerialization.data(fromPropertyList: domain, format: .xml, options: 0)
            try data.write(to: Self.fixtures.appending(path: name + ".plist"))
        }
    }

    @Test("The golden hot and cold blobs read: hot alone at open, every count once cold is read")
    func goldenHotColdRead() throws {
        let folder = TestSuites()
        try loadFixture("churn-hot-v1", into: folder.suites.churn)
        try loadFixture("hot-v1", into: folder.suites.hot)
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.opening == .opened)
        let urls = Self.goldenPages.map(\.url)
        // Hot: A's visit since the merge (`p` 1), and the copy of B.
        let hot = try CompactBlob.decode(try #require(folder.hot?.data(forKey: "hot")), key: "hot")
        #expect(String(decoding: hot, as: UTF8.self).contains("\"p\":1"))
        #expect(store.recentHistory(limit: 5).map(\.url.absoluteString) == urls)
        #expect(store.topSites(limit: 5).first?.url.absoluteString == urls[0], "A from top, 3 and 1 since")
        #expect(store.topSites(limit: 5).first?.visitCount == 4)
        #expect(store.coldDecodes == 0)
        let all = store.allHistory()
        #expect(all.map(\.url.absoluteString) == urls)
        #expect(all.map(\.visitCount) == [4, 1])
        #expect(all.map(\.title) == Self.goldenPages.map(\.title))
        #expect(StoredTime.seconds(all[0].lastVisited) == 800_000_500)
        #expect(store.session()?.selected == Self.goldenTab)
    }

    private func loadFixture(_ name: String, into suite: String) throws {
        let data = try Data(contentsOf: Self.fixtures.appending(path: name + ".plist"))
        let domain = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        UserDefaults.standard.setPersistentDomain(domain, forName: suite)
    }

    @Test("The golden blobs of the first plain-store build read with every value as written")
    func goldenBlobsRead() throws {
        let folder = TestSuites()
        try loadFixture("churn-v1", into: folder.suites.churn)
        try loadFixture("addondata-v1", into: folder.suites.addOnData)
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.opening == .opened)

        let history = store.recentHistory(limit: 10)
        #expect(history.map(\.url.absoluteString) == Self.goldenPages.reversed().map(\.url))
        #expect(history.map(\.title) == Self.goldenPages.reversed().map(\.title))
        #expect(history.map(\.visitCount) == [1, 3])
        #expect(history.map { StoredTime.seconds($0.lastVisited) } == [800_000_100, 800_000_000])
        // Ids are made from the page, so the phone's Library can delete by one after a relaunch.
        let id = try #require(history.last?.id)
        #expect(store.visit(id: id)?.title == "Page A")

        let session = try #require(store.session())
        #expect(session.selected == Self.goldenTab)
        #expect(session.tabs.map(\.id) == [Self.goldenTab, Self.goldenOther])
        #expect(session.tabs[0].opened == 4 && session.tabs[1].opened == 5)
        #expect(
            session.tabs[0].history == TabHistory(state: Data([1, 2, 3]), webKit: "622", sessionStorage: Data([9])))
        #expect(session.tabs[0].tree == Data("tree".utf8))
        #expect(session.tabs[1].url == nil && session.tabs[1].history == nil)

        let key = "example.com/watch\nvideo.example/a.mp4"
        #expect(store.playbackPosition(forKey: key) == 125.5)
        let watching = try #require(store.continueWatching(limit: 5).first)
        #expect(watching.title == "A Film" && watching.duration == 5_400)
        #expect(StoredTime.seconds(watching.updated) == 800_000_200)
        #expect(store.subtitleDelay(forKey: key) == -1.5)
        #expect(store.subtitleFile(forKey: key)?.cues == [SubtitleCue(start: 1, end: 2.5, text: "Merhaba")])
        #expect(store.scriptValues(owner: "userscript:abc") == ["state": "{\"count\":2}"])

        // The next visit continues the visit sequence after the largest stored, so it is the newest.
        store.recordVisit(title: "Next", url: page(1), at: StoredTime.date(1))
        #expect(store.recentHistory(limit: 1).first?.title == "Next")
    }

    // MARK: Damaged and newer blobs

    private func storedHistory(_ folder: TestSuites) -> Data? { folder.churn?.data(forKey: "history") }

    /// Cold as a merge leaves it: `rows` in the churn suite's history blob.
    private func writeCold(_ folder: TestSuites, _ rows: [VisitRow]) throws {
        let blob = CompactBlob.encode(try StoredList.json(rows, version: 1), codec: .lzma, key: "history")
        folder.churn?.set(blob, forKey: "history")
    }

    private func row(_ n: Int, title: String, count: Int = 1, sequence: Int) -> VisitRow {
        VisitRow(
            address: page(n).absoluteString, title: title, seconds: 800_000_000 + n, count: count, sequence: sequence)
    }

    @Test("A history blob a newer build wrote is kept byte for byte while this build records visits")
    func newerHistoryIsNeverOverwritten() throws {
        let folder = TestSuites()
        try writeCold(folder, [row(1, title: "Kept", sequence: 1)])
        // The same rows under a list version this build does not know.
        let payload = try CompactBlob.decode(try #require(storedHistory(folder)), key: "history")
        let newer = String(decoding: payload, as: UTF8.self).replacingOccurrences(of: "\"v\":1", with: "\"v\":2")
        let blob = CompactBlob.encode(Data(newer.utf8), codec: .lzma, key: "history")
        folder.churn?.set(blob, forKey: "history")

        let store = BrowserStore.open(suites: folder.suites)
        guard case .repaired(let kept) = store.opening else {
            Issue.record("expected .repaired, got \(store.opening)")
            return
        }
        #expect(kept.count == 1 && kept[0].hasPrefix("history") && kept[0].contains("newer"))
        // Past the merge point too: a merge must never write over it.
        store.mergeAt = 5
        for n in 0..<8 { store.recordVisit(title: n == 7 ? "This run" : "Visit \(n)", url: page(2 + n)) }
        store.setSubtitleDelay(1, forKey: "film")
        store.flush()
        #expect(storedHistory(folder) == blob, "nothing this run saved replaced the newer blob")
        #expect(store.recentHistory(limit: 1).map(\.title) == ["This run"], "the run still has its own visits")
        #expect(BrowserStore.open(suites: folder.suites).subtitleDelay(forKey: "film") == 1, "the other lists write")
    }

    @Test("A damaged blob is kept as it is; the other lists open and write")
    func damagedIsNeverOverwritten() throws {
        let folder = TestSuites()
        try writeCold(folder, [row(1, title: "Lost", sequence: 1)])
        let first = BrowserStore.open(suites: folder.suites)
        first.setPlaybackPosition(30, forKey: "film")
        first.flush()
        var blob = try #require(storedHistory(folder))
        blob[blob.count - 1] ^= 0xFF
        folder.churn?.set(blob, forKey: "history")

        let store = BrowserStore.open(suites: folder.suites)
        guard case .repaired(let kept) = store.opening else {
            Issue.record("expected .repaired, got \(store.opening)")
            return
        }
        #expect(kept.count == 1 && kept[0].contains("damaged"))
        #expect(store.playbackPosition(forKey: "film") == 30)
        store.recordVisit(title: "This run", url: page(2))
        store.flush()
        #expect(storedHistory(folder) == blob)
    }

    @Test("Clear History, which the user asks for, removes a damaged history blob too")
    func clearHistoryRemovesDamaged() throws {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.recordVisit(title: "Lost", url: page(1))
        first.flush()
        folder.churn?.set(Data("WBSB-not-a-blob".utf8), forKey: "history")
        let store = BrowserStore.open(suites: folder.suites)
        store.clearHistory()
        store.recordVisit(title: "After", url: page(2))
        store.flush()
        #expect(BrowserStore.open(suites: folder.suites).recentHistory(limit: 5).map(\.title) == ["After"])
    }

    @Test("A blob moved under another list's key is refused there")
    func wrongKeyIsRefused() throws {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.setPlaybackPosition(30, forKey: "film")
        first.flush()
        folder.churn?.set(try #require(folder.churn?.data(forKey: "positions")), forKey: "delays")
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.playbackPosition(forKey: "film") == 30)
        #expect(store.subtitleDelayCount() == 0)
        #expect(store.readOnly["delays"] != nil)
    }

    @Test("Rows that do not decode are dropped one by one, and two rows of one page merge")
    func rowsReadOneByOne() throws {
        let folder = TestSuites()
        // Row 2 lacks its sequence (a damaged or foreign row); rows 1 and 3 are the same page.
        let json = """
            {"v":1,"r":[{"u":"https://example.com/a","t":"Old title","d":100,"c":2,"s":1},\
            {"u":"https://example.com/b","t":"No sequence","d":200,"c":1},\
            {"u":"https://example.com/a/","t":"New title","d":300,"c":1,"s":5},\
            {"u":"https://example.com/c","t":"C","d":250,"c":1,"s":3}]}
            """
        folder.churn?.set(CompactBlob.encode(Data(json.utf8), codec: .lzma, key: "history"), forKey: "history")
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.opening == .opened)
        let entries = store.recentHistory(limit: 10)
        #expect(entries.map(\.title) == ["New title", "C"])
        #expect(entries.first?.visitCount == 3)
        #expect(store.loadReport.contains("history: 1 rows did not read"))
    }

    // MARK: Trimming

    /// The clock on a TV can be wrong or set back; trimming by date would then delete the pages just
    /// visited. The visit sequence only goes up.
    @Test("Past 5,000 pages the page visited longest ago by sequence goes, whatever the clock said")
    func trimBySequenceNotClock() {
        let store = BrowserStore.inMemory()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for n in 0..<BrowserStore.maxHistoryPages {
            store.recordVisit(title: "Page \(n)", url: page(n), at: start + Double(n))
        }
        // The clock is set back a year, then two more pages are visited.
        store.recordVisit(title: "After the clock", url: page(90_001), at: start - 365 * 86_400)
        store.recordVisit(title: "Revisited", url: page(10), at: start - 365 * 86_400 + 1)
        #expect(store.historyCount() == BrowserStore.maxHistoryPages)
        let newest = store.recentHistory(limit: 2).map(\.title)
        #expect(newest == ["Revisited", "After the clock"], "newest by sequence, not by date")
        #expect(store.historyMatches("Page 0", limit: 1).isEmpty, "the first page visited went")
        #expect(!store.historyMatches("After the clock", limit: 1).isEmpty)
    }

    @Test("History past its share is trimmed from the lowest sequence until it fits, and written")
    func trimToShare() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        // Titles that do not compress: 5,000 of them take far more than history's share.
        var seed: UInt64 = 11
        store.visits = (0..<BrowserStore.maxHistoryPages).map { n in
            let title = String(
                (0..<120).map { _ in
                    seed = seed &* 6_364_136_223_846_793_005 &+ 1
                    return Character(UnicodeScalar(UInt8(97 + (seed >> 33) % 26)))
                })
            return VisitRow(address: page(n).absoluteString, title: title, seconds: n, count: 1, sequence: n + 1)
        }
        store.nextSequence = BrowserStore.maxHistoryPages + 1
        store.changed(.history)
        store.flush()
        let stored = try #require(storedHistory(folder))
        #expect(stored.count <= ChurnList.history.share)
        #expect(store.historyCount() < BrowserStore.maxHistoryPages)
        #expect(store.visits.last?.s == BrowserStore.maxHistoryPages, "the newest page stayed")
        #expect(BrowserStore.open(suites: folder.suites).historyCount() == store.historyCount())
    }

    @Test("A session past its share leaves out the Back and Forward lists of the tabs opened longest ago first")
    func sessionWithinShare() throws {
        var seed: UInt64 = 5
        func noise(_ count: Int) -> Data {
            Data(
                (0..<count).map { _ in
                    seed = seed &* 6_364_136_223_846_793_005 &+ 1
                    return UInt8(truncatingIfNeeded: seed >> 33)
                })
        }
        let tabs = (0..<40).map { n in
            SavedSession.Tab(
                id: UUID(), url: page(n), title: "Tab \(n)", opened: n,
                history: TabHistory(state: noise(8_000), webKit: "622"))
        }
        let rows = tabs.enumerated().map { index, tab in
            TabRow(
                i: tab.id, u: tab.url?.absoluteString, t: tab.title, o: tab.opened ?? index, s: index == 0 ? true : nil,
                w: "622", h: tab.history?.state, x: nil, r: nil)
        }
        let blob = try #require(try BrowserStore.sessionBlob(rows, share: ChurnList.tabs.share))
        #expect(blob.count <= ChurnList.tabs.share)
        let list = try #require(try? BrowserStore.decode(blob, key: "tabs", as: TabRow.self).get())
        #expect(list.r.count == 40, "every tab is written")
        #expect(list.r[0].h != nil, "the selected tab keeps its list")
        #expect(list.r[1].h == nil, "the tab opened longest ago lost its list first")
        #expect(list.r[39].h != nil, "the newest tabs keep theirs")
    }

    // MARK: Writing

    @Test("An older encode never lands over a newer one, whatever order the writer meets them in")
    func generationsOrderWrites() throws {
        let name = "BrowserTests.writer.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let writer = StoreWriter(suite: try #require(StoreSuite(name: name, cap: ChurnList.cap)))
        let newer = Data("newer".utf8)
        let older = Data("older".utf8)
        #expect(writer.runNow(.init(key: "tabs", generation: 2) { .blob(newer) }) == .written(bytes: newer.count))
        #expect(writer.runNow(.init(key: "tabs", generation: 1) { .blob(older) }) == .skipped)
        #expect(UserDefaults(suiteName: name)?.data(forKey: "tabs") == newer)
    }

    @Test("Deleting a profile cancels its pending writes, so none brings its suites back")
    func cancelStopsWrites() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        store.recordVisit(title: "Pending", url: page(1))
        store.setScriptValue("1", forKey: "k", owner: "userscript:a")
        BrowserStore.cancelWrites(churnSuite: folder.suites.churn)
        UserDefaults.standard.removePersistentDomain(forName: folder.suites.churn)
        UserDefaults.standard.removePersistentDomain(forName: folder.suites.addOnData)
        // Later changes and a flush (the app going to the background) write nothing either.
        store.recordVisit(title: "Later", url: page(2))
        store.flush()
        #expect(UserDefaults.standard.persistentDomain(forName: folder.suites.churn)?.isEmpty ?? true)
        #expect(UserDefaults.standard.persistentDomain(forName: folder.suites.addOnData)?.isEmpty ?? true)
    }

    @Test("A change is written by itself after the quiet time, without a flush; a visit to hot alone")
    func writesAfterQuiet() async throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        store.quiet = 0.05
        store.hotQuiet = 0.05
        store.recordVisit(title: "Soon", url: page(1))
        store.setPlaybackPosition(30, forKey: "film")
        func written() -> Bool {
            folder.hot?.data(forKey: "hot") != nil && folder.churn?.data(forKey: "positions") != nil
        }
        // The write should happen: wait until it does, for up to a minute, which only a hang reaches.
        // A starved CI runner held tests for 30 s (2026-12-17); the 2 s this waited could fail.
        let giveUp = ContinuousClock.now + .seconds(60)
        while !written(), ContinuousClock.now < giveUp { try await Task.sleep(for: .milliseconds(20)) }
        #expect(written())
        #expect(storedHistory(folder) == nil, "a visit rewrites the small hot suite, not the churn suite's history")
    }
}

/// What add-ons store is theirs, and the app's own data must never pay for it: a write past the add-on's
/// budget, or past the suite's 400 KB with every other add-on's, is refused to the add-on and nothing is
/// trimmed to make room.
@MainActor @Suite(.serialized) struct AddOnDataTests {
    /// Letters that do not compress much, so the stored size stays near the JSON's.
    private func noise(_ count: Int, seed: UInt64) -> String {
        var state = seed | 1
        return String(
            (0..<count).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Character(UnicodeScalar(UInt8(33 + (state >> 33) % 90)))
            }
        ).replacingOccurrences(of: "\\", with: "/").replacingOccurrences(of: "\"", with: "'")
    }

    /// Fills `owner` with about `kilobytes` of values in 60 KB pieces.
    private func fill(_ store: BrowserStore, _ owner: String, kilobytes: Int, seed: UInt64) -> Bool {
        var written = 0
        var index = 0
        while written < kilobytes * 1024 {
            let value = "\"" + noise(min(60 * 1024, kilobytes * 1024 - written), seed: seed + UInt64(index)) + "\""
            guard store.setScriptValue(value, forKey: "k\(index)", owner: owner) else { return false }
            written += value.utf8.count
            index += 1
        }
        return true
    }

    @Test("Past the suite's 400 KB a write is refused although the add-on is within its own budget")
    func suiteCapRefuses() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        #expect(fill(store, "extension:a", kilobytes: 210, seed: 1))
        store.flush()
        #expect(fill(store, "extension:b", kilobytes: 210, seed: 1_000))
        store.flush()
        func room() -> Int { BrowserStore.addOnDataCap - StoreSuite.measuredBytes(ofSuite: folder.suites.addOnData) }
        // Small add-ons take the suite until less is left than the next value needs; how much their
        // values compress decides how many that takes.
        var piece = 0
        while room() >= 50 * 1024, piece < 40 {
            let small = "\"" + noise(8 * 1024, seed: 5_000 + UInt64(piece)) + "\""
            // One piece per add-on: each other add-on counts as stored, so the suite fills up close.
            guard store.setScriptValue(small, forKey: "p", owner: "extension:d\(piece)") else { break }
            store.flush()
            piece += 1
        }
        #expect(room() > 0 && room() < 60 * 1024, "less room than the next value needs: \(room())")
        let before = store.scriptValues(owner: "extension:a")
        let value = "\"" + noise(60 * 1024, seed: 2_000) + "\""
        #expect(ScriptStorageBudget.allows(setting: "k", to: value, in: [:]), "within the add-on's own budget")
        #expect(!store.setScriptValue(value, forKey: "k", owner: "extension:c"), "past the suite's cap")
        #expect(store.scriptValues(owner: "extension:c").isEmpty)
        #expect(store.setScriptValue("\"small\"", forKey: "k", owner: "extension:c"), "what fits still goes in")
        store.flush()
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.scriptValues(owner: "extension:a") == before, "nothing of the others was trimmed")
        #expect(reopened.scriptValues(owner: "extension:b").count == 4)
        #expect((0..<piece).allSatisfy { reopened.scriptValues(owner: "extension:d\($0)").count == 1 })
        #expect(reopened.scriptValues(owner: "extension:c") == ["k": "\"small\""])
        #expect(StoreSuite.measuredBytes(ofSuite: folder.suites.addOnData) <= BrowserStore.addOnDataCap)
    }

    @Test("Values still waiting to be written count at their full size, so quick writes cannot pass the cap together")
    func pendingCountsInFull() throws {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        #expect(fill(store, "extension:a", kilobytes: 190, seed: 1))
        #expect(fill(store, "extension:b", kilobytes: 190, seed: 500))
        #expect(!fill(store, "extension:c", kilobytes: 30, seed: 900))
        store.flush()
        #expect(StoreSuite.measuredBytes(ofSuite: folder.suites.addOnData) <= BrowserStore.addOnDataCap)
    }

    @Test("The upper bound counts a value's JSON exactly as JSONEncoder writes it, escapes included")
    func jsonLengthIsExact() throws {
        let values = ["plain": "\"text\"", "quotes": "{\"a\":\"b\\\\c\"}", "control": "line\nbreak\t\u{01}", "ü": "ğ😀"]
        let rows = values.sorted { $0.key < $1.key }.map { AddOnValueRow(k: $0.key, v: $0.value) }
        let json = try StoredList.json(rows, version: 1)
        let bound = BrowserStore.upperBound(owner: "o", values)
        #expect(SuiteSize.entry(key: "o", dataBytes: json.count + CompactBlob.headerBytes) <= bound)
    }

    @Test("An add-on's damaged blob is kept as it is; its writes stay in memory, the others' are written")
    func damagedOwnerIsKept() throws {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.setScriptValue("1", forKey: "k", owner: "userscript:a")
        first.setScriptValue("2", forKey: "k", owner: "userscript:b")
        first.flush()
        let damaged = Data("WBSB damaged".utf8)
        folder.addOnData?.set(damaged, forKey: "userscript:a")
        let store = BrowserStore.open(suites: folder.suites)
        #expect(store.scriptValues(owner: "userscript:a").isEmpty)
        #expect(store.setScriptValue("3", forKey: "k", owner: "userscript:a"))
        #expect(store.setScriptValue("4", forKey: "k", owner: "userscript:b"))
        store.flush()
        #expect(folder.addOnData?.data(forKey: "userscript:a") == damaged)
        #expect(BrowserStore.open(suites: folder.suites).scriptValues(owner: "userscript:b") == ["k": "4"])
    }
}

/// The figures docs/storage.md quotes. Printed, not asserted: they depend on the machine.
@MainActor @Suite struct StoreBenchmarkTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STORE_BENCHMARK"] == "1"))
    func benchmark() {
        for line in StoreBenchmark.run(prefix: "BrowserTests.bench.\(UUID().uuidString)") {
            print("benchmark " + line)
        }
    }
}
