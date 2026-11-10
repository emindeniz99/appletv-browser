import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

private final class Folder {
    let url = FileManager.default.temporaryDirectory.appending(path: "SubtitleFileStoreTests-\(UUID().uuidString)")
    var store: URL { url.appending(path: "Store/wb.store") }
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// A subtitle file sent from the phone comes back when the same video plays again, from the
/// profile's store. It must not grow the store without end (20 files, 8 MB), and every history
/// delete must take it, since a film's subtitle file says what was watched.
@MainActor @Suite struct SubtitleFileStoreTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func entry(_ name: String, bytes: Int = 10) -> SubtitleFile.Entry {
        let text = String(repeating: "ş", count: bytes)
        return SubtitleFile.Entry(name: name, cues: [SubtitleCue(start: 1, end: 2, text: text)])
    }

    @Test("A file is kept per video, replaced by a later one, and nil removes it")
    func perVideo() {
        let store = BrowserStore.inMemory()
        #expect(store.subtitleFile(forKey: "a") == nil)
        store.setSubtitleFile(entry("one.srt"), forKey: "a")
        store.setSubtitleFile(entry("two.srt"), forKey: "a")
        store.setSubtitleFile(entry("b.srt"), forKey: "b")
        #expect(store.subtitleFile(forKey: "a") == entry("two.srt"))
        #expect(store.subtitleFileCount() == 2)
        store.setSubtitleFile(nil, forKey: "a")
        #expect(store.subtitleFile(forKey: "a") == nil && store.subtitleFileCount() == 1)
    }

    @Test("Past 20 files the oldest go and the newest stay")
    func keepsNewest() {
        let store = BrowserStore.inMemory()
        for n in 0..<(SubtitleFile.maxEntries + 3) {
            store.setSubtitleFile(entry("\(n).srt"), forKey: "v\(n)", at: start + Double(n))
        }
        #expect(store.subtitleFileCount() == SubtitleFile.maxEntries)
        #expect(store.subtitleFile(forKey: "v2") == nil)
        #expect(store.subtitleFile(forKey: "v3") != nil)
        #expect(store.subtitleFile(forKey: "v\(SubtitleFile.maxEntries + 2)") != nil)
    }

    @Test("Past 8 MB in all the oldest go, and a file just written stays")
    func sizeCap() {
        let store = BrowserStore.inMemory()
        // "ş" is two bytes: each file is a little over a third of the cap.
        let third = SubtitleFile.maxStoredBytes / 6
        for n in 0..<4 { store.setSubtitleFile(entry("\(n)", bytes: third), forKey: "v\(n)", at: start + Double(n)) }
        #expect(store.subtitleFileBytes() <= SubtitleFile.maxStoredBytes)
        #expect(store.subtitleFile(forKey: "v0") == nil && store.subtitleFile(forKey: "v1") == nil)
        #expect(store.subtitleFile(forKey: "v3") != nil)
    }

    @Test("Clear History (and so Clear History On Exit and Reset Everything) clears the files")
    func clearHistory() {
        let store = BrowserStore.inMemory()
        store.setSubtitleFile(entry("a.srt"), forKey: "a")
        store.clearHistory()
        #expect(store.subtitleFileCount() == 0)
    }

    @Test("The Library's deletes take the files of the pages and the time they take, and leave the rest")
    func libraryDeletes() {
        let store = BrowserStore.inMemory()
        let page = "example.com/articles/3\nvideo.example/a.mp4"
        let other = "other.example/watch\nvideo.example/b.mp4"
        store.recordVisit(title: "Film", url: URL(string: "https://example.com/articles/3")!, at: start)
        let visit = store.recentHistory(limit: 1)[0]
        store.setSubtitleFile(entry("a.srt"), forKey: page, at: start)
        store.setSubtitleFile(entry("b.srt"), forKey: other, at: start)
        store.removeVisits(ids: [visit.id])
        #expect(store.subtitleFile(forKey: page) == nil && store.subtitleFile(forKey: other) != nil)

        store.setSubtitleFile(entry("a.srt"), forKey: page, at: start)
        store.removeVisits(onSite: "example.com")
        #expect(store.subtitleFile(forKey: page) == nil && store.subtitleFile(forKey: other) != nil)

        store.setSubtitleFile(entry("late.srt"), forKey: "late", at: start + 600)
        store.removeVisits(since: start + 300)
        #expect(store.subtitleFile(forKey: "late") == nil && store.subtitleFile(forKey: other) != nil)
    }

    @Test("A file survives reopening the store file, its Turkish letters intact")
    func survivesReopening() {
        let folder = Folder()
        BrowserStore.open(at: folder.store).setSubtitleFile(entry("Film.tr.srt", bytes: 3), forKey: "a")
        #expect(BrowserStore.open(at: folder.store).subtitleFile(forKey: "a") == entry("Film.tr.srt", bytes: 3))
    }
}
