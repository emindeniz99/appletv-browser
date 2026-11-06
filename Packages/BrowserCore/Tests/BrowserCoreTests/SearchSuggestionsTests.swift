import BrowserCore
import Foundation
import Testing

/// Suggestions send what the user is typing to a server on every keystroke. These tests pin down who may
/// receive it and when: only the engine the user chose, only when they opted in, never from a private tab,
/// and never an address they are about to visit.
@Suite struct SearchSuggestionsTests {
    @Test("Suggestions start switched off, so nothing typed leaves the TV until the user opts in")
    func offByDefault() {
        #expect(SearchSuggestions.enabledByDefault == false)
    }

    @Test("With suggestions off, no engine is asked", arguments: SearchEngine.allCases)
    func disabledSendsNothing(engine: SearchEngine) {
        #expect(SearchSuggestions.request(for: "apple tv", engine: engine, enabled: false, isPrivate: false) == nil)
    }

    @Test("A private tab never asks for suggestions, even with the setting on", arguments: SearchEngine.allCases)
    func privateTabSendsNothing(engine: SearchEngine) {
        #expect(SearchSuggestions.request(for: "apple tv", engine: engine, enabled: true, isPrivate: true) == nil)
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
