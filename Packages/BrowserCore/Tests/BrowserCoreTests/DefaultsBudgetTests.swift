import BrowserCore
import Foundation
import Testing

/// UserDefaults is the only storage tvOS keeps for us, and it has a budget near 500 KB. History and the tab
/// session grow without the user doing anything, so they must stay inside their share however long the URLs
/// get, while an ordinary amount of browsing is kept whole.
@Suite struct DefaultsBudgetTests {
    private struct Entry: Codable, Equatable {
        var id = UUID()
        var title: String
        var url: String
        var lastVisited = Date(timeIntervalSinceReferenceDate: 784_000_000)
        var visitCount = 3
    }

    private func entry(_ n: Int, urlLength: Int = 180) -> Entry {
        let path = String(repeating: "a", count: max(0, urlLength - 30))
        return Entry(title: "Page \(n) with a typical title of some length", url: "https://example.com/\(n)/\(path)")
    }

    private func bytes(_ items: [Entry]) throws -> Int { try JSONEncoder().encode(items).count }

    @Test("Trimmed items fit the byte share as the app writes them, and no more could fit")
    func fitsTheShareExactly() throws {
        let share = DefaultsBudget.Share(maxItems: 1_000, maxBytes: 10 * 1024, maxItemBytes: 2 * 1024)
        let items = (0..<200).map { entry($0) }
        let kept = DefaultsBudget.trimmed(items, to: share)
        #expect(try bytes(kept) <= share.maxBytes)
        #expect(try bytes(Array(items.prefix(kept.count + 1))) > share.maxBytes)
    }

    @Test("When history is over its share the newest visits stay and the oldest go")
    func keepsTheNewest() {
        let share = DefaultsBudget.Share(maxItems: 1_000, maxBytes: 4 * 1024, maxItemBytes: 2 * 1024)
        let newestFirst = (0..<100).map { entry($0) }
        let kept = DefaultsBudget.trimmed(newestFirst, to: share)
        #expect(!kept.isEmpty)
        #expect(kept == Array(newestFirst.prefix(kept.count)))
    }

    @Test("One huge URL is left out instead of pushing out the pages around it")
    func dropsAnOversizedItem() {
        let share = DefaultsBudget.history
        let items = [entry(0), entry(1, urlLength: 60_000), entry(2)]
        #expect(DefaultsBudget.trimmed(items, to: share) == [items[0], items[2]])
    }

    @Test("The item count is capped even when the bytes would allow more")
    func capsTheCount() {
        let share = DefaultsBudget.Share(maxItems: 3, maxBytes: 1024 * 1024, maxItemBytes: 2 * 1024)
        #expect(DefaultsBudget.trimmed((0..<10).map { entry($0) }, to: share).count == 3)
    }

    @Test("400 visits to pages with ordinary URLs are all kept")
    func ordinaryHistoryIsKeptWhole() {
        let history = (0..<400).map { entry($0, urlLength: 220) }
        #expect(DefaultsBudget.trimmed(history, to: DefaultsBudget.history).count == 400)
    }

    @Test("A full tab strip of ordinary tabs is saved whole")
    func fullTabStripIsSaved() {
        let tabs = (0..<24).map { entry($0, urlLength: 600) }
        #expect(DefaultsBudget.trimmed(tabs, to: DefaultsBudget.session).count == 24)
    }

    @Test("History and the session together leave at least half the budget for bookmarks and settings")
    func sharesLeaveRoom() {
        #expect(DefaultsBudget.history.maxBytes + DefaultsBudget.session.maxBytes <= DefaultsBudget.total / 2)
    }
}
