import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// The store's part of a profile backup (docs/storage.md, Backup): what it gives a backup is what
/// a restore puts back, and a restore never doubles a page or a video the store already has.
@MainActor @Suite struct BackupStoreTests {
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("History, video positions and subtitle delays come out and go back in unchanged")
    func roundTrip() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "One", url: URL(string: "https://one.example/a")!, at: date)
        store.recordVisit(title: "One", url: URL(string: "https://one.example/a")!, at: date + 5)
        store.recordVisit(title: "Two", url: URL(string: "https://two.example/")!, at: date - 60)
        store.setPlaybackPosition(
            42, forKey: "one.example/a\ncdn.example/v.mp4", page: URL(string: "https://one.example/a"), title: "Film",
            duration: 600, at: date)
        store.setSubtitleDelay(1.5, forKey: "one.example/a\ncdn.example/v.mp4", at: date)

        let other = BrowserStore.inMemory()
        other.restoreHistory(StoreWrite(clear: false, add: store.allHistory()))
        other.restoreVideo(
            VideoWrite(clear: false, positions: store.allPlaybackPositions(), subtitleDelays: store.allSubtitleDelays())
        )
        #expect(other.allHistory() == store.allHistory())
        // "Two" was visited last, with a clock that said earlier: newest goes by the visit, not the date.
        #expect(other.allHistory().map(\.title) == ["Two", "One"])
        #expect(other.allHistory().last?.visitCount == 2, "the count travels, not one visit per entry")
        #expect(other.allPlaybackPositions() == store.allPlaybackPositions())
        #expect(other.allSubtitleDelays() == store.allSubtitleDelays())
        #expect(other.continueWatching(limit: 10).map(\.title) == ["Film"], "Continue Watching shows it again")
    }

    @Test("A page already in history keeps its record; clearing for Replace leaves the video positions")
    func mergeAndClear() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "Here", url: URL(string: "https://one.example/a")!, at: date)
        store.setPlaybackPosition(10, forKey: "k", at: date)
        let incoming = [
            BackupVisit(url: URL(string: "https://one.example/a")!, title: "File", lastVisited: date, visitCount: 9),
            BackupVisit(url: URL(string: "https://new.example/")!, title: "New", lastVisited: date, visitCount: 1),
        ]
        store.restoreHistory(StoreWrite(clear: false, add: incoming))
        #expect(store.historyCount() == 2)
        #expect(store.allHistory().first { $0.url.host == "one.example" }?.title == "Here")
        store.restoreHistory(StoreWrite(clear: true, add: [incoming[1]]))
        #expect(store.allHistory().map(\.title) == ["New"])
        #expect(store.playbackPositionCount() == 1, "history and video are separate sections")
    }

    @Test("Restored tabs join the saved session after its tabs, or replace them with the file's selected one")
    func tabs() {
        let store = BrowserStore.inMemory()
        let here = SavedSession.Tab(id: UUID(), url: URL(string: "https://here.example/"), title: "Here", opened: 4)
        store.saveSession(SavedSession(tabs: [here], selected: here.id))
        let incoming = [
            BackupTab(url: URL(string: "https://a.example/"), title: "A"),
            BackupTab(url: URL(string: "https://b.example/"), title: "B", selected: true),
        ]
        store.restoreTabs(TabWrite(closeAll: false, open: incoming))
        let merged = store.session()
        #expect(merged?.tabs.map(\.title) == ["Here", "A", "B"])
        #expect(merged?.selected == here.id, "the tab on screen stays on screen")
        #expect(merged?.tabs.map(\.opened) == [4, 5, 6], "newer than every tab there was")
        store.restoreTabs(TabWrite(closeAll: true, open: incoming))
        let replaced = store.session()
        #expect(replaced?.tabs.map(\.title) == ["A", "B"])
        #expect(replaced?.selected == replaced?.tabs.last?.id)
    }
}
