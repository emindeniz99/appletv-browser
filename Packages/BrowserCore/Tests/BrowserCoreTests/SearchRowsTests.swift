import BrowserCore
import Foundation
import Testing

/// The search screen lists the person's own sites before the engine's guesses, with the row Return
/// would act on first and Find on This Page last (DESIGN.md, The search screen). The order is the
/// design, so each rule has a test that fails when it moves.
@Suite struct SearchRowsTests {
    private let engines = SearchEngines()

    private func site(_ title: String, _ address: String, bookmark: Bool = false) -> SiteMatch {
        SiteMatch(id: UUID(), title: title, url: URL(string: address)!, isBookmark: bookmark)
    }

    @Test("Nothing typed gives no rows: the screen shows Favorites instead")
    func nothingTyped() {
        #expect(
            SearchSuggestions.rows(for: "  ", engines: engines, sites: [], suggestions: ["a"], pageIsOpen: true)
                .isEmpty)
    }

    @Test("The order is: the row Return acts on, top hit, sites, suggestions, Find on This Page")
    func order() {
        let top = site("Example", "https://example.com/", bookmark: true)
        let other = site("An exam guide", "https://school.example/guide")
        let rows = SearchSuggestions.rows(
            for: "exam", engines: engines, sites: [other, top], suggestions: ["exam dates"], pageIsOpen: true)
        #expect(
            rows == [
                .search(engine: engines.defaultEngine.name, text: "exam"), .topHit(top), .site(other),
                .suggestion("exam dates"), .findOnPage,
            ])
    }

    @Test("The person's own sites come before the engine's suggestions")
    func ownSitesBeforeGuesses() {
        let mine = site("Notes", "https://notes.example/")
        let rows = SearchSuggestions.rows(
            for: "no", engines: engines, sites: [mine], suggestions: ["north pole"], pageIsOpen: false)
        let own = rows.firstIndex { $0.id.hasPrefix("top|") || $0.id.hasPrefix("site|") }
        let guess = rows.firstIndex { $0.id.hasPrefix("suggestion|") }
        #expect(own != nil && guess != nil && own! < guess!)
    }

    @Test("Without an open page there is no Find on This Page row")
    func noFindWithoutAPage() {
        let rows = SearchSuggestions.rows(
            for: "word", engines: engines, sites: [], suggestions: [], pageIsOpen: false)
        #expect(!rows.contains(.findOnPage))
    }

    @Test("An engine's keyword leads with Quick Website Search")
    func keywordLeads() throws {
        let entry = try #require(engines.entries.first { $0.keyword != nil })
        let rows = SearchSuggestions.rows(
            for: "\(entry.keyword!) cats", engines: engines, sites: [], suggestions: [], pageIsOpen: true)
        #expect(rows.first == .keywordSearch(engine: entry.name, words: "cats"))
    }

    @Test("An address leads with Go to, not a search")
    func addressLeadsWithGoTo() {
        let rows = SearchSuggestions.rows(
            for: "example.com", engines: engines, sites: [], suggestions: [], pageIsOpen: false)
        #expect(rows.first == .goTo("example.com"))
    }

    @Test("The engine echoing the typed words is dropped: the search row already does that")
    func echoDropped() {
        let rows = SearchSuggestions.rows(
            for: "Apple TV", engines: engines, sites: [], suggestions: ["apple tv", "apple tv plus"],
            pageIsOpen: false)
        #expect(rows.contains(.suggestion("apple tv plus")))
        #expect(!rows.contains(.suggestion("apple tv")))
    }

    @Test("A top hit starts with the text; a site that only contains it is a match, not the top hit")
    func topHitNeedsAPrefix() {
        let contains = site("Learn Swift", "https://learn.example/")
        #expect(SearchSuggestions.topHit(for: "swift", in: [contains]) == nil)
        let starts = site("Swift news", "https://news.example/")
        #expect(SearchSuggestions.topHit(for: "swift", in: [contains, starts]) == starts)
    }

    @Test("The top hit matches a host without its scheme or www, and a bookmark wins over history")
    func topHitHostAndBookmark() {
        let visited = site("", "https://www.example.com/page")
        let saved = site("Example home", "https://example.com/", bookmark: true)
        #expect(SearchSuggestions.topHit(for: "https://www.exam", in: [visited, saved]) == saved)
        #expect(SearchSuggestions.topHit(for: "exam", in: [visited]) == visited)
    }

    @Test("A completed address is the first row, above the row Return acts on, and is the top hit")
    func completionFirst() {
        let completed = site("", "https://example.com/")
        let page = site("Example page", "https://example.com/page")
        let rows = SearchSuggestions.rows(
            for: "exam", engines: engines, completion: completed, sites: [page], suggestions: ["exam dates"],
            pageIsOpen: false)
        // The field cannot show the completion, so Return still acts on the text: that row stays,
        // second. No title-prefix top hit beside it: the completion is the top hit.
        #expect(
            rows == [
                .completion(completed), .search(engine: engines.defaultEngine.name, text: "exam"), .site(page),
                .suggestion("exam dates"),
            ])
    }

    @Test("Part of a visited page's address, as the phone's Fill sends it: the page completes, Go to keeps the text")
    func partOfAPageAddress() throws {
        let visited = AddressCompletion.Candidate(
            id: UUID(), title: "Test", url: URL(string: "http://127.0.0.1:8200/test")!, visitCount: 1,
            lastVisited: Date(), isBookmark: false)
        let completion = try #require(AddressCompletion.best(for: "127.0.0.1:8200/te", in: [visited], now: Date()))
        let rows = SearchSuggestions.rows(
            for: "127.0.0.1:8200/te", engines: engines, completion: completion, sites: [], suggestions: [],
            pageIsOpen: false)
        // Fill and Go acts as Return: on the row for the text, which the completion does not replace.
        #expect(rows == [.completion(completion), .goTo("127.0.0.1:8200/te")])
        #expect(completion.url.absoluteString == "http://127.0.0.1:8200/test")
    }

    @Test("The completed site is not listed again under Bookmarks and History")
    func completionNotRepeated() {
        let completed = site("", "https://example.com/")
        let sameHome = site("Example", "https://www.example.com")
        let rows = SearchSuggestions.rows(
            for: "exam", engines: engines, completion: completed, sites: [sameHome], suggestions: [],
            pageIsOpen: false)
        #expect(rows.filter { if case .site = $0 { true } else { false } }.isEmpty)
    }

    @Test("The top hit is listed once: not again among the sites")
    func topHitNotRepeated() {
        let only = site("Example", "https://example.com/")
        let rows = SearchSuggestions.rows(
            for: "exam", engines: engines, sites: [only], suggestions: [], pageIsOpen: false)
        #expect(rows.filter { $0 == .topHit(only) || $0 == .site(only) }.count == 1)
        #expect(rows.contains(.topHit(only)))
    }

    // MARK: Dictation (C8)

    @Test("An address dictation left in spoken form gets the Go to row for the address it means")
    func spokenAddressGoesTo() {
        let rows = SearchSuggestions.rows(
            for: "Example dot com.", engines: engines, sites: [], suggestions: [], pageIsOpen: false)
        #expect(rows.first == .goTo("example.com"))
    }

    @Test(
        "Words that can be a spoken address also offer a search for them as they stand, under the address",
        arguments: ["cooking with dot art", "Example dot com."])
    func spokenAddressCanBeSearched(text: String) {
        let rows = SearchSuggestions.rows(
            for: text, engines: engines, sites: [], suggestions: [], pageIsOpen: false)
        #expect(rows.count == 2)
        #expect(rows.last == .search(engine: engines.defaultEngine.name, text: text))
        // What the row hands on is searched: as an address it would open the site after all.
        let engine = engines.defaultEngine
        #expect(URLResolver.url(from: text, engine: engine) == engine.searchURL(for: text))
    }

    @Test("An address as it is typed offers no search: with a full stop after it, it is still that address")
    func typedAddressIsNoSearch() {
        for text in ["example.com", "example.com.", "www.example.com/a"] {
            let rows = SearchSuggestions.rows(
                for: text, engines: engines, sites: [], suggestions: [], pageIsOpen: false)
            #expect(!rows.contains { if case .search = $0 { true } else { false } }, "\(text): \(rows)")
        }
    }

    @Test("Return opens the cleaned address too, so it does what the row above it says")
    func returnOpensTheCleanedAddress() {
        #expect(
            SearchSuggestions.submission(for: " w w w example dot com ", engines: engines, dictated: false)
                == "www.example.com")
        #expect(
            SearchSuggestions.submission(for: "Hacker news.com", engines: engines, dictated: true) == "hackernews.com")
    }

    @Test("A typed search keeps its words: only dictation runs words together into a host")
    func typedSearchStaysASearch() {
        let rows = SearchSuggestions.rows(
            for: "hacker news.com", engines: engines, sites: [], suggestions: [], pageIsOpen: false)
        #expect(rows.first == .search(engine: engines.defaultEngine.name, text: "hacker news.com"))
        #expect(
            SearchSuggestions.submission(for: "hacker news.com", engines: engines, dictated: false)
                == "hacker news.com")
    }

    @Test("A Quick Website Search keyword wins over a spoken address: the person typed the keyword")
    func keywordBeforeSpokenAddress() throws {
        let entry = try #require(engines.entries.first { $0.keyword != nil })
        let text = "\(entry.keyword!) example dot com"
        #expect(SearchSuggestions.submission(for: text, engines: engines, dictated: true) == text)
    }
}
