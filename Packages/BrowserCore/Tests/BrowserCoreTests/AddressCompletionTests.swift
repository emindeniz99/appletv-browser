import BrowserCore
import Foundation
import Testing

/// Address completion (C35): typing the start of a site the person uses puts that site first on the
/// search screen. The rules here are the ones the candidate file chose over the others, so each has
/// a test that fails when the rule changes: what matches, how a host is weighed, and what opens.
@Suite struct AddressCompletionTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let day: TimeInterval = 86_400

    private func visited(
        _ address: String, _ visits: Int, daysAgo: Double, title: String = ""
    ) -> AddressCompletion.Candidate {
        AddressCompletion.Candidate(
            id: UUID(), title: title, url: URL(string: address)!, visitCount: visits,
            lastVisited: now - daysAgo * Self.day, isBookmark: false)
    }

    private func saved(_ address: String, title: String = "") -> AddressCompletion.Candidate {
        AddressCompletion.Candidate(
            id: UUID(), title: title, url: URL(string: address)!, visitCount: 0, lastVisited: nil, isBookmark: true)
    }

    private func best(_ text: String, _ candidates: [AddressCompletion.Candidate]) -> String? {
        AddressCompletion.best(for: text, in: candidates, now: now)?.url.absoluteString
    }

    // MARK: What matches

    @Test("The text matches the start of a host, without its scheme or www, in any case")
    func hostPrefix() {
        let page = visited("https://www.news.example/today", 3, daysAgo: 1)
        #expect(best("ne", [page]) == "https://www.news.example/")
        #expect(best("NEWS.ex", [page]) == "https://www.news.example/")
        #expect(best("https://www.ne", [page]) == "https://www.news.example/")
        // Inside the host is a match for Bookmarks and History, not a completion.
        #expect(best("ews", [page]) == nil)
        #expect(best("today", [page]) == nil)
    }

    @Test("Words with a space are a search, never an address to complete")
    func wordsDoNotComplete() {
        let page = visited("https://news.example/", 3, daysAgo: 1)
        #expect(best("news ex", [page]) == nil)
        #expect(best("   ", [page]) == nil)
    }

    @Test("The whole address typed gives no completion: the Go to row already opens it")
    func nothingLeftToComplete() {
        let page = visited("https://news.example/", 3, daysAgo: 1)
        #expect(best("news.example", [page]) == nil)
        #expect(best("www.news.example/", [page]) == nil)
    }

    @Test("A local test server's host and port complete, as a visited page on it was")
    func hostWithPort() {
        let page = visited("http://127.0.0.1:8123/pages/form.html", 1, daysAgo: 0)
        #expect(best("127.0", [page]) == "http://127.0.0.1:8123/")
    }

    @Test("Only web pages complete, not the app's own or a data address")
    func onlyWebPages() {
        let candidates = [visited("file:///tmp/news.html", 9, daysAgo: 0), visited("about:blank", 9, daysAgo: 0)]
        #expect(best("ne", candidates) == nil)
        #expect(best("ab", candidates) == nil)
    }

    // MARK: Which site wins: frecency

    @Test("A site visited often this month beats one visited once today (recency alone would not)")
    func frequencyBeatsRecency() {
        let often = visited("https://news.example/", 20, daysAgo: 3)
        let once = visited("https://newsletter.example/", 1, daysAgo: 0)
        #expect(best("new", [once, often]) == "https://news.example/")
    }

    @Test("Visits fade: a site used a lot a year ago loses to one used this week (a raw count would not)")
    func oldVisitsFade() {
        let lastYear = visited("https://maps.example/", 60, daysAgo: 365)
        let thisWeek = visited("https://mail.example/", 4, daysAgo: 2)
        #expect(best("ma", [lastYear, thisWeek]) == "https://mail.example/")
    }

    @Test("A host weighs all its pages together: many pages visited once outweigh one page visited twice")
    func hostSumsItsPages() {
        let pages = (1...5).map { visited("https://video.example/watch/\($0)", 1, daysAgo: 1) }
        let other = visited("https://vintage.example/", 2, daysAgo: 1)
        #expect(best("v", pages + [other]) == "https://video.example/")
    }

    @Test("A bookmark completes though never visited, and counts as one visit today")
    func bookmarks() {
        #expect(best("rec", [saved("https://recipes.example/home", title: "Recipes")]) == "https://recipes.example/")
        let regular = visited("https://read.example/", 5, daysAgo: 1)
        #expect(best("re", [saved("https://recipes.example/"), regular]) == "https://read.example/")
    }

    @Test("Equal weights: the shorter host wins, so the row does not swap between keystrokes")
    func ties() {
        let long = visited("https://newsletter.example/", 2, daysAgo: 1)
        let short = visited("https://news.example/", 2, daysAgo: 1)
        #expect(best("new", [long, short]) == "https://news.example/")
        #expect(best("new", [short, long]) == "https://news.example/")
    }

    // MARK: What opens

    @Test("A host completes to its front page, https when any of its pages was")
    func frontPage() {
        let pages = [
            visited("http://shop.example/cart?item=1", 2, daysAgo: 1),
            visited("https://shop.example/account", 1, daysAgo: 1),
        ]
        #expect(best("sh", pages) == "https://shop.example/")
        #expect(best("sh", [visited("http://shop.example/cart", 2, daysAgo: 1)]) == "http://shop.example/")
    }

    @Test("The row shows the front page's own title when it was visited, else the host")
    func title() {
        let home = visited("https://shop.example/", 1, daysAgo: 1, title: "Shop home")
        let cart = visited("https://shop.example/cart", 5, daysAgo: 1, title: "Cart")
        #expect(AddressCompletion.best(for: "sh", in: [cart, home], now: now)?.displayTitle == "Shop home")
        #expect(AddressCompletion.best(for: "sh", in: [cart], now: now)?.displayTitle == "shop.example")
    }

    @Test("With a / the text completes a page's address, and that page opens")
    func pagePrefix() {
        let docs = visited("https://dev.example/docs/start", 4, daysAgo: 1, title: "Start")
        let blog = visited("https://dev.example/blog/post", 9, daysAgo: 1)
        #expect(best("dev.example/d", [docs, blog]) == "https://dev.example/docs/start")
        #expect(best("dev.example/", [docs, blog]) == "https://dev.example/blog/post")
    }

    // MARK: Edit Address

    @Test("Edit Address offers a web page's address, not the start page's or the app's own")
    func editableAddress() {
        #expect(
            AddressCompletion.editableAddress(URL(string: "https://news.example/a?b=1"))
                == "https://news.example/a?b=1")
        #expect(AddressCompletion.editableAddress(nil) == nil)
        #expect(AddressCompletion.editableAddress(URL(string: "about:blank")) == nil)
        #expect(AddressCompletion.editableAddress(URL(fileURLWithPath: "/tmp/page.html")) == nil)
    }
}
