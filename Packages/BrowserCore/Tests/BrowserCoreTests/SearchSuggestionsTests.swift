import BrowserCore
import Foundation
import Testing

/// Suggestions send what the user is typing to a server on every keystroke. These tests pin down who may
/// receive it and when: only the engine the user chose, only while the setting is on (it starts on, owner
/// 2026-12-05), from private tabs as from normal ones, never with cookies, and never an address they are
/// about to visit.
@Suite struct SearchSuggestionsTests {
    @Test("Suggestions start switched on: a search sends the same words to the same engine anyway")
    func onByDefault() {
        #expect(SearchSuggestions.enabledByDefault == true)
    }

    /// The setting is a registered default (`BrowserSettings`), never written for a profile that did not
    /// choose. So a profile that turned suggestions off under the old default has `false` stored, and the
    /// new default must not win over it; a profile that never chose gets the new default.
    @Test("A profile that turned suggestions off keeps them off when the default becomes on")
    func storedOffSurvivesTheDefault() throws {
        let key = "settings.searchSuggestions"
        let chose = "SearchSuggestionsTests.chose.\(UUID())"
        let never = "SearchSuggestionsTests.never.\(UUID())"
        let choseOff = try #require(UserDefaults(suiteName: chose))
        let neverChose = try #require(UserDefaults(suiteName: never))
        defer {
            choseOff.removePersistentDomain(forName: chose)
            neverChose.removePersistentDomain(forName: never)
        }
        choseOff.set(false, forKey: key)
        for suite in [choseOff, neverChose] { suite.register(defaults: [key: SearchSuggestions.enabledByDefault]) }
        #expect(choseOff.bool(forKey: key) == false)
        #expect(neverChose.bool(forKey: key) == true)
    }

    @Test("With suggestions off, no engine is asked, from a normal or a private tab", arguments: SearchEngine.allCases)
    func disabledSendsNothing(engine: SearchEngine) {
        #expect(SearchSuggestions.request(for: "apple tv", engine: engine, enabled: false, isPrivate: false) == nil)
        #expect(SearchSuggestions.request(for: "apple tv", engine: engine, enabled: false, isPrivate: true) == nil)
    }

    /// Until 2026-12-05 a private tab never asked. The owner changed it: what a private tab searches goes
    /// to the engine anyway. What must still hold is that the request is the normal one, with no cookies,
    /// so the engine cannot tie it to a signed-in session.
    @Test(
        "A private tab asks the same engine the same way as a normal tab, without cookies",
        arguments: SearchEngine.allCases.filter(\.offersSuggestions))
    func privateTabAsksWithoutCookies(engine: SearchEngine) throws {
        let request = try #require(
            SearchSuggestions.request(for: "apple tv", engine: engine, enabled: true, isPrivate: true))
        #expect(request == SearchSuggestions.request(for: "apple tv", engine: engine, enabled: true, isPrivate: false))
        #expect(request.httpShouldHandleCookies == false)
    }

    @Test(
        "Each engine's suggestions come from that engine's own domain, not from Google for every engine",
        arguments: SearchEngine.allCases.filter(\.offersSuggestions))
    func onlyTheChosenEngineIsAsked(engine: SearchEngine) throws {
        let request = try #require(
            SearchSuggestions.request(for: "apple tv", engine: engine, enabled: true, isPrivate: false))
        let suggestHost = try #require(request.url?.host())
        let searchHost = try #require(engine.searchURL(for: "apple tv").host())
        #expect(registrableDomain(suggestHost) == registrableDomain(searchHost))
        #expect(request.url?.scheme == "https")
        if engine != .google { #expect(!suggestHost.contains("google")) }
    }

    @Test("An engine without a suggestion endpoint (Startpage) is never sent anything, even with the setting on")
    func engineWithoutEndpointSendsNothing() {
        #expect(!SearchEngine.startpage.offersSuggestions)
        #expect(SearchSuggestions.request(for: "apple tv", engine: .startpage, enabled: true, isPrivate: false) == nil)
    }

    @Test(
        "An address being typed is not sent anywhere: it is a page to visit, not a search",
        arguments: ["example.com", "https://intranet.example.com/reset?token=abc", "192.168.1.10:8080"])
    func addressesAreNotSent(input: String) {
        #expect(SearchSuggestions.request(for: input, engine: .google, enabled: true, isPrivate: false) == nil)
    }

    @Test("A single character is not worth a request")
    func shortInputSendsNothing() {
        #expect(SearchSuggestions.request(for: " a ", engine: .duckDuckGo, enabled: true, isPrivate: false) == nil)
    }

    @Test("Requests carry no cookies and skip caches, so the engine cannot tie them to a signed-in session")
    func requestsAreStateless() throws {
        let request = try #require(
            SearchSuggestions.request(for: "apple tv", engine: .bing, enabled: true, isPrivate: false))
        #expect(request.httpShouldHandleCookies == false)
        #expect(request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
    }

    @Test("Typed text cannot add parameters to the engine's URL")
    func queryIsEncoded() throws {
        let typed = "cats&client=other"
        let request = try #require(
            SearchSuggestions.request(for: typed, engine: .google, enabled: true, isPrivate: false))
        let url = try #require(request.url)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.filter { $0.name == "q" }.map(\.value) == [typed])
        #expect(items.filter { $0.name == "client" }.map(\.value) == ["firefox"])
    }

    @Test("An OpenSearch answer becomes its list of suggestions, capped for the screen")
    func parsesOpenSearch() throws {
        let body = try #require(#"["apple tv",["apple tv","apple tv+","","apple tv 4k"],[],{}]"#.data(using: .utf8))
        #expect(SearchSuggestions.parse(body) == ["apple tv", "apple tv+", "apple tv 4k"])
        #expect(SearchSuggestions.parse(body, limit: 1) == ["apple tv"])
    }

    @Test(
        "Anything that is not an OpenSearch answer gives no suggestions rather than garbage",
        arguments: ["<html>blocked</html>", #"{"query":"a","suggestions":["b"]}"#, "[\"a\"]", ""])
    func rejectsOtherBodies(body: String) {
        #expect(SearchSuggestions.parse(Data(body.utf8)).isEmpty)
    }

    /// The last two labels of a host: enough to tell google.com from duckduckgo.com or ecosia.org.
    private func registrableDomain(_ host: String) -> String {
        host.split(separator: ".").suffix(2).joined(separator: ".")
    }
}
