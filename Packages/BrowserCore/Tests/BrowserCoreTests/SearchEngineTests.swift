import BrowserCore
import Foundation
import Testing

/// The engine list grew with Nebula's Yahoo and Startpage. The choice is stored in settings, and a search
/// sends the user's words to the engine, so these pin down that the default and the stored names stay put
/// and that each engine gets the words in the parameter it reads.
@Suite struct SearchEngineTests {
    @Test("Google stays the default engine")
    func googleIsDefault() {
        #expect(SearchEngine.default == .google)
    }

    @Test("Engines saved before the new ones were added still load from settings")
    func storedNamesStillLoad() {
        for stored in ["google", "duckDuckGo", "bing", "brave", "ecosia"] {
            #expect(SearchEngine(rawValue: stored) != nil, "\(stored) no longer loads")
        }
    }

    @Test(
        "Yahoo reads the query from p and Startpage from query, each on its own https site",
        arguments: [
            (SearchEngine.yahoo, "search.yahoo.com", "p"), (SearchEngine.startpage, "www.startpage.com", "query"),
        ])
    func newEnginesQuery(engine: SearchEngine, host: String, parameter: String) throws {
        let url = engine.searchURL(for: "apple tv & more")
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == host)
        #expect(components.queryItems == [URLQueryItem(name: parameter, value: "apple tv & more")])
    }

    @Test("Every engine has a distinct name for the Settings picker")
    func namesAreDistinct() {
        let names = SearchEngine.allCases.map(\.name)
        #expect(Set(names).count == names.count)
    }
}
