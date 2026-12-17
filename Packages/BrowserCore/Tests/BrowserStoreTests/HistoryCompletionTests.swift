import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// The pages history hands address completion (C35). Completion weighs every page of a host, so the
/// store must hand them all, however many newer pages there are: a list cut to the newest few, as
/// the search screen's Bookmarks and History is, would let a site visited often last week lose to
/// one opened once today.
@MainActor @Suite struct HistoryCompletionTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Every page whose host starts with the text, older ones too, and nothing that only contains it")
    func hostPrefix() {
        let store = BrowserStore.inMemory()
        for n in 0..<5 {
            store.recordVisit(title: "Story \(n)", url: URL(string: "https://www.news.example/\(n)")!, at: start)
        }
        // Thirty newer pages elsewhere, more than the search screen's list keeps.
        for n in 0..<30 {
            store.recordVisit(
                title: "Other \(n)", url: URL(string: "https://other.example/\(n)")!, at: start + Double(60 + n))
        }
        store.recordVisit(title: "Has news inside", url: URL(string: "https://goodnews.example/")!, at: start + 100)
        let found = store.historyCompletions("news")
        #expect(Set(found.map(\.title)) == Set((0..<5).map { "Story \($0)" }))
    }

    @Test("With a / the address must start with the text")
    func pagePrefix() {
        let store = BrowserStore.inMemory()
        store.recordVisit(title: "Docs", url: URL(string: "https://dev.example/docs/start")!, at: start)
        store.recordVisit(title: "Blog", url: URL(string: "https://dev.example/blog/1")!, at: start)
        #expect(store.historyCompletions("dev.example/d").map(\.title) == ["Docs"])
    }

    @Test("Each page keeps its visit count and last visit, which the ranking weighs")
    func countsKept() throws {
        let store = BrowserStore.inMemory()
        let url = URL(string: "https://mail.example/inbox")!
        for n in 0..<3 { store.recordVisit(title: "Inbox", url: url, at: start + Double(n)) }
        let entry = try #require(store.historyCompletions("mail").first)
        #expect(entry.visitCount == 3)
        #expect(entry.lastVisited == start + 2)
    }
}
