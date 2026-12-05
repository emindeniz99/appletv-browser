import BrowserCore
import Foundation
import Testing

/// Recent Searches say what the profile searched for, so they follow history's rules (owner, 2026-12-05):
/// only searches, never addresses; never from a private tab or Guest; a short list, newest first, with no
/// repeats. The clock is fixed, so the order is the test's.
@Suite struct RecentSearchesTests {
    private let engines = SearchEngines()
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func add(_ inputs: [String], isPrivate: Bool = false) -> [RecentSearch] {
        var list: [RecentSearch] = []
        for (index, input) in inputs.enumerated() {
            list = RecentSearches.adding(
                input, to: list, engines: engines, isPrivate: isPrivate, at: date + Double(index))
        }
        return list
    }

    @Test("Searches are kept newest first, with the time they were made")
    func newestFirst() {
        let list = add(["apple tv", "weather"])
        #expect(list.map(\.text) == ["weather", "apple tv"])
        #expect(list.map(\.searched) == [date + 1, date])
    }

    @Test("Only five are kept, the number the screen shows; the oldest goes")
    func capIsFive() {
        let list = add((1...7).map { "search \($0)" })
        #expect(RecentSearches.limit == 5)
        #expect(list.map(\.text) == ["search 7", "search 6", "search 5", "search 4", "search 3"])
    }

    @Test("A search made again moves to the top instead of showing twice, whatever its case")
    func repeatMovesToTop() {
        let list = add(["apple tv", "weather", "Apple TV"])
        #expect(list.map(\.text) == ["Apple TV", "weather"])
        #expect(list.first?.searched == date + 2)
    }

    @Test(
        "An address typed or picked is not a search and is not kept",
        arguments: [
            "example.com", "https://www.example.com/page", "localhost:8080", "  ",
        ])
    func addressesAreNotKept(input: String) {
        #expect(add([input]).isEmpty)
    }

    @Test("A keyword search is a search and is kept as typed, so choosing it searches the same engine again")
    func keywordSearchKept() {
        #expect(add(["yt cats"]).map(\.text) == ["yt cats"])
    }

    @Test("A private tab (or Guest) never adds a search, and leaves the profile's list as it was")
    func privateTabKeepsNothing() {
        let before = add(["weather"])
        let after = RecentSearches.adding("secret words", to: before, engines: engines, isPrivate: true, at: date + 9)
        #expect(after == before)
        #expect(add(["secret words"], isPrivate: true).isEmpty)
    }

    @Test("A very long search is kept cut to 200 characters, so the store's row stays small")
    func longSearchIsCut() {
        let long = String(repeating: "word ", count: 100)
        #expect(add([long]).first?.text.count == RecentSearches.maxLength)
    }

    @Test("A restore merges or replaces, newest first, with no repeats and no more than five")
    func restore() {
        let here = [RecentSearch(text: "here", searched: date + 10), RecentSearch(text: "both", searched: date)]
        let file = [
            RecentSearch(text: "Both", searched: date + 5), RecentSearch(text: "file", searched: date + 1),
            RecentSearch(text: "", searched: date + 20),
        ]
        #expect(RecentSearches.restored(file, here: here, replace: false).map(\.text) == ["here", "Both", "file"])
        #expect(RecentSearches.restored(file, here: here, replace: true).map(\.text) == ["Both", "file"])
        let many = (0..<9).map { RecentSearch(text: "s\($0)", searched: date + Double($0)) }
        #expect(RecentSearches.restored(many, here: [], replace: true).count == RecentSearches.limit)
    }
}
