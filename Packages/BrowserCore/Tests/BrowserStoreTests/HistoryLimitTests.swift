import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private func page(_ n: Int, host: String = "example.com") -> URL {
    URL(string: "https://\(host)/articles/\(n)")!
}

/// Remove History Items (docs/storage.md, Remove History Items). The owner's promise is that
/// nothing older than the chosen limit stays in history, Frequently Visited or Continue Watching,
/// whatever path brought it there (a visit long ago, cold history never read this run, a restored
/// backup), while Manually keeps today's behaviour and the 5,000-page cap holds under every choice.
/// A launch must still decode only hot when cold holds nothing past the limit.
@MainActor @Suite(.serialized) struct HistoryLimitTests {
    /// The fixed clock: half past an hour, so the hour rule shows.
    static let hour = Date(timeIntervalSinceReferenceDate: 800_002_800)
    let now = Self.hour + 1_800
    static let day: TimeInterval = 86_400

    private func store(_ limit: HistoryLimit = .manually) -> BrowserStore {
        let store = BrowserStore.inMemory()
        store.clock = { [now] in now }
        store.historyLimit = limit
        return store
    }

    private func titles(_ store: BrowserStore) -> Set<String> {
        Set(store.recentHistory(limit: 10_000).map(\.title))
    }

    // MARK: The limit's boundary

    @Test(
        "A page goes once its last visit is older than the limit, counted from the start of the hour",
        arguments: HistoryLimit.allCases.filter { $0 != .manually })
    func boundary(_ limit: HistoryLimit) throws {
        let days = try #require(limit.days)
        let age = Double(days) * Self.day
        let store = store()
        // At the limit, measured from the hour: stays. A second before it: goes.
        store.recordVisit(title: "at the limit", url: page(1), at: Self.hour - age)
        store.recordVisit(title: "a second past", url: page(2), at: Self.hour - age - 1)
        // Past the limit by 20 minutes from now, but inside the hour the cutoff counts from: stays
        // until the next hour (a page goes within the hour after it passes the limit).
        store.recordVisit(title: "inside the hour", url: page(3), at: now - age - 1_200)
        store.recordVisit(title: "today", url: page(4), at: now - 60)
        store.historyLimit = limit
        #expect(titles(store) == ["at the limit", "inside the hour", "today"])
        // An hour later the cutoff has moved past both older pages.
        store.clock = { [now] in now + 3_600 }
        store.applyHistoryLimit()
        #expect(titles(store) == ["today"])
    }

    @Test("Safari's day counts: one month is 31 days, one year 365")
    func days() {
        #expect(HistoryLimit.allCases.map(\.days) == [1, 7, 14, 31, 365, nil])
    }

    @Test("A profile that never chose, or holds a choice this build does not know, removes after one year")
    func defaultIsOneYear() {
        #expect(HistoryLimit(stored: nil) == .oneYear)
        #expect(HistoryLimit(stored: "afterADecade") == .oneYear)
        #expect(HistoryLimit(stored: "manually") == .manually)
        // A backup or iCloud carries every choice, and nothing else.
        let rule = BackupSettings.rules["settings.historyLimit"]
        #expect(rule == .choice(HistoryLimit.allCases.map(\.rawValue)))
        #expect(BackupSettings.validated(.text("afterADecade"), rule!) == nil)
    }

    // MARK: Manually and the cap

    @Test("Manually keeps pages of any age; only the 5,000-page cap removes")
    func manuallyKeepsEverything() {
        let store = store(.manually)
        store.recordVisit(title: "ten years ago", url: page(0), at: now - 3_650 * Self.day)
        store.applyHistoryLimit()
        #expect(titles(store) == ["ten years ago"])
        for n in 1...BrowserStore.maxHistoryPages { store.recordVisit(title: "\(n)", url: page(n), at: now) }
        #expect(store.historyCount() == BrowserStore.maxHistoryPages)
        #expect(!titles(store).contains("ten years ago"), "the cap took the lowest sequence")
    }

    @Test("Under a limit the cap still holds, and old pages go even when history is under the cap")
    func capWithLimit() {
        let store = store(.oneYear)
        for n in 0..<10 { store.recordVisit(title: "old \(n)", url: page(n), at: now - 400 * Self.day) }
        for n in 10..<(BrowserStore.maxHistoryPages + 20) {
            store.recordVisit(title: "\(n)", url: page(n), at: now - 60)
        }
        #expect(store.historyCount() == BrowserStore.maxHistoryPages, "the cap holds under a limit")
        let few = self.store(.manually)
        few.recordVisit(title: "old", url: page(1), at: now - 400 * Self.day)
        few.recordVisit(title: "new", url: page(2), at: now)
        few.historyLimit = .oneYear
        #expect(titles(few) == ["new"], "two pages are far under the cap, and the old one still goes")
    }

    // MARK: Frequently Visited and Continue Watching

    @Test("Frequently Visited is counted again from what is left, also as hot's `top` holds it after a relaunch")
    func frequentlyVisited() throws {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.clock = { [now] in now }
        first.mergeAt = 5
        for _ in 0..<10 {
            first.recordVisit(title: "Old favourite", url: page(1, host: "old.example"), at: now - 400 * Self.day)
        }
        for _ in 0..<2 { first.recordVisit(title: "Recent", url: page(2, host: "new.example"), at: now - 60) }
        for n in 3..<8 { first.recordVisit(title: "Once \(n)", url: page(n, host: "h\(n).example"), at: now - 60) }
        first.flush()
        first.flush()
        #expect(first.topSites(limit: 1).first?.title == "Old favourite", "the most visited page leads under Manually")

        let second = BrowserStore.open(suites: folder.suites)
        second.clock = { [now] in now }
        second.historyLimit = .oneYear
        second.waitForCold("test")
        second.flush()
        #expect(second.topSites(limit: 12).map(\.title).contains("Old favourite") == false)
        #expect(second.topSites(limit: 1).first?.title == "Recent")

        // A relaunch answers Frequently Visited from `top` before cold is read: it was made again.
        let third = BrowserStore.open(suites: folder.suites)
        #expect(!third.isAllHistoryLoaded)
        #expect(third.topSites(limit: 1).first?.title == "Recent")
        #expect(!third.topSites(limit: 12).map(\.title).contains("Old favourite"))
    }

    @Test("Continue Watching's positions go with the limit, and the Top Shelf hears it")
    func videoPositions() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.setPlaybackPosition(
            120, forKey: "old", page: page(1), title: "Old film", duration: 3_600, at: now - 40 * Self.day)
        first.setPlaybackPosition(
            300, forKey: "new", page: page(2), title: "New film", duration: 3_600, at: now - Self.day)
        first.flush()

        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        var shelfHeard = false
        store.onPositionsChange = { shelfHeard = true }
        store.historyLimit = .oneMonth
        #expect(store.playbackPosition(forKey: "old") == nil)
        #expect(store.playbackPosition(forKey: "new") == 300)
        #expect(store.continueWatching(limit: 10).map(\.title) == ["New film"])
        #expect(shelfHeard, "the Top Shelf's Continue Watching follows the positions")
        store.flush()
        #expect(
            BrowserStore.open(suites: folder.suites).playbackPosition(forKey: "old") == nil, "written, not only hidden")
    }

    /// A subtitle file from the phone, small enough that several fit.
    private func subtitles(_ text: String) -> SubtitleFile.Entry {
        SubtitleFile.Entry(name: "\(text).srt", cues: [SubtitleCue(start: 1, end: 2, text: text)])
    }

    @Test("Subtitle delays go with the limit: their key names the page, so an old one tells what was watched")
    func subtitleDelays() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.setSubtitleDelay(1.5, forKey: "old", at: now - 40 * Self.day)
        first.setSubtitleDelay(-0.5, forKey: "new", at: now - Self.day)
        first.flush()

        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        store.historyLimit = .oneMonth
        #expect(store.subtitleDelay(forKey: "old") == 0, "an old delay is gone: the video starts with none")
        #expect(store.subtitleDelay(forKey: "new") == -0.5)
        store.flush()
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.subtitleDelay(forKey: "old") == 0, "written, not only hidden")
        #expect(reopened.subtitleDelayCount() == 1)
    }

    @Test("Recent Searches go with the limit, by when they were made, and Manually keeps them")
    func recentSearches() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.recordSearch("old words", engines: SearchEngines(), isPrivate: false, at: now - 40 * Self.day)
        first.recordSearch("new words", engines: SearchEngines(), isPrivate: false, at: now - Self.day)
        first.flush()
        #expect(store().recentSearches().isEmpty, "a fresh store under Manually holds none")

        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        #expect(store.recentSearches().count == 2, "Manually: an old search stays")
        store.historyLimit = .oneMonth
        #expect(store.recentSearches().map(\.text) == ["new words"], "an old search is gone from the screen")
        store.flush()
        #expect(BrowserStore.open(suites: folder.suites).recentSearches().count == 1, "written, not only hidden")
    }

    @Test("Subtitle files from the phone go with the limit, by when they were last saved")
    func subtitleFiles() {
        let folder = TestSuites()
        let first = BrowserStore.open(suites: folder.suites)
        first.setSubtitleFile(subtitles("old"), forKey: "old", at: now - 40 * Self.day)
        first.setSubtitleFile(subtitles("new"), forKey: "new", at: now - Self.day)
        first.flush()

        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        store.historyLimit = .oneMonth
        #expect(store.subtitleFile(forKey: "old") == nil)
        #expect(store.subtitleFile(forKey: "new") == subtitles("new"))
        store.flush()
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.subtitleFile(forKey: "old") == nil, "written, not only hidden")
        #expect(reopened.subtitleFileCount() == 1)
        // Manually keeps a file of any age, as it keeps everything else.
        let kept = BrowserStore.inMemory()
        kept.setSubtitleFile(subtitles("ancient"), forKey: "ancient", at: now - 3_650 * Self.day)
        kept.applyHistoryLimit()
        #expect(kept.subtitleFileCount() == 1)
    }

    // MARK: Cold, saves and restores

    /// A profile with 300 pages merged into cold, the first 100 visited `oldDays` ago.
    private func merged(_ folder: TestSuites, oldDays: Double) {
        let store = BrowserStore.open(suites: folder.suites)
        for n in 0..<300 {
            store.recordVisit(title: "Page \(n)", url: page(n), at: n < 100 ? now - oldDays * Self.day : now - 60)
        }
        store.flush()
        store.flush()
    }

    @Test("Pages only in cold go: cold is read in the background, then both blobs are written")
    func coldPagesGo() {
        let folder = TestSuites()
        merged(folder, oldDays: 400)
        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        var pruned = false
        store.onHistoryPruned = { pruned = true }
        store.historyLimit = .oneYear
        store.waitForCold("test")
        store.flush()
        #expect(pruned, "the views showing history fetch again")
        #expect(store.coldDecodes == 1)
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.historyCount() == 200)
        #expect(!reopened.allHistory().contains { $0.title == "Page 0" })
    }

    @Test("A launch whose cold holds nothing past the limit decodes no cold, as hot says")
    func launchReadsNoColdWhenNothingIsOld() {
        let folder = TestSuites()
        merged(folder, oldDays: 30)
        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        store.historyLimit = .oneYear
        store.recordVisit(title: "New", url: page(9_000), at: now)
        store.flush()
        #expect(store.coldDecodes == 0, "hot's note of cold's oldest visit is within the year")
        // A year later the same launch must read cold, and the old pages go.
        let later = BrowserStore.open(suites: folder.suites)
        later.clock = { [now] in now + 340 * Self.day }
        later.historyLimit = .oneYear
        later.waitForCold("test")
        later.flush()
        #expect(later.coldDecodes == 1)
        #expect(BrowserStore.open(suites: folder.suites).historyCount() == 201)
    }

    @Test("A hot written before the limit existed has no note of cold's oldest: cold is read once, then never")
    func missingNoteIsWrittenOnce() throws {
        let folder = TestSuites()
        merged(folder, oldDays: 30)
        // Hot as an older build wrote it: the same rows without `o`.
        let blob = try #require(folder.hot?.data(forKey: "hot"))
        var object = try #require(
            try JSONSerialization.jsonObject(with: CompactBlob.decode(blob, key: "hot")) as? [String: Any])
        #expect(object["o"] != nil, "this build writes the note")
        object["o"] = nil
        let json = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        folder.hot?.set(CompactBlob.encode(json, codec: .lzfse, key: "hot"), forKey: "hot")

        let first = BrowserStore.open(suites: folder.suites)
        first.clock = { [now] in now }
        first.historyLimit = .oneYear
        first.waitForCold("test")
        first.flush()
        #expect(first.coldDecodes == 1, "unknown is read once")
        #expect(first.historyCount() == 300, "nothing was past the year")
        let second = BrowserStore.open(suites: folder.suites)
        second.clock = { [now] in now }
        second.historyLimit = .oneYear
        second.flush()
        #expect(second.coldDecodes == 0, "the note was written")
    }

    @Test("Every save applies the limit: a page that ages past it while the app runs goes at the next visit's save")
    func savesApplyTheLimit() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        var clock = now
        store.clock = { clock }
        store.historyLimit = .oneDay
        store.recordVisit(title: "Morning", url: page(1), at: now)
        store.flush()
        clock = now + 2 * Self.day
        store.recordVisit(title: "Two days on", url: page(2), at: clock)
        store.flush()
        #expect(titles(store) == ["Two days on"])
        #expect(BrowserStore.open(suites: folder.suites).allHistory().map(\.title) == ["Two days on"])
    }

    @Test("A restored backup's old pages and positions get the same rule when the restore is saved")
    func restoreGetsTheRule() {
        let folder = TestSuites()
        let store = BrowserStore.open(suites: folder.suites)
        store.clock = { [now] in now }
        store.historyLimit = .oneWeek
        store.restoreHistory(
            StoreWrite(
                clear: false,
                add: [
                    BackupVisit(url: page(1), title: "Restored, recent", lastVisited: now - Self.day, visitCount: 3),
                    BackupVisit(url: page(2), title: "Restored, old", lastVisited: now - 30 * Self.day, visitCount: 9),
                ]))
        store.restoreVideo(
            VideoWrite(
                clear: false,
                positions: [
                    BackupVideoPosition(
                        key: "old", position: 50, updated: now - 30 * Self.day, page: page(2).absoluteString,
                        title: "Old film", duration: 600)
                ], subtitleDelays: []))
        #expect(titles(store) == ["Restored, recent"])
        #expect(store.playbackPosition(forKey: "old") == nil)
        let reopened = BrowserStore.open(suites: folder.suites)
        #expect(reopened.allHistory().map(\.title) == ["Restored, recent"])
        #expect(reopened.playbackPosition(forKey: "old") == nil)
    }
}
