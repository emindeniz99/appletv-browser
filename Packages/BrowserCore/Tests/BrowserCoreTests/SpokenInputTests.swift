import BrowserCore
import Foundation
import Testing

/// Siri hands the app text as it heard it. "Open youtube.com" must open the site, not search for
/// "YouTube dot com.", and a favourite's name must find that favourite however Siri spelt it.
@Suite struct SpokenInputTests {
    @Test(
        "A spoken address opens the site, whatever way Siri wrote it",
        arguments: [
            "youtube.com",
            "YouTube.com",
            "youtube.com.",
            "  YouTube dot com ",
            "youtube nokta com",
            "YouTube Dot Com",
        ])
    func spokenAddressOpensTheSite(spoken: String) throws {
        let url = try #require(SpokenInput.address(spoken, engine: .google))
        #expect(url.absoluteString == "https://youtube.com")
    }

    @Test(
        "Each language's dot, as Apple's dictation lists it, joins an address",
        arguments: [
            "youtube Punkt com", "youtube point com", "youtube punto com", "youtube ponto com", "YouTube Nokta Com",
            "youtube ドット com", "youtubeドットcom", "youtube 점 com", "youtube点com", "youtube 圆点 com", "youtube。com",
            "youtube.com。",
        ])
    func spokenDotInOtherLanguages(spoken: String) throws {
        let url = try #require(SpokenInput.address(spoken, engine: .google))
        #expect(url.absoluteString == "https://youtube.com")
    }

    @Test(
        "A dot word that would not make an address leaves the words as said: a search for them",
        arguments: [
            "le point de vente", "punto de venta", "connect the dot to the line", "Punkt für Punkt", "3点5",
            "youtubepunktcom", "dot com",
        ])
    func spokenDotOnlyInAnAddress(spoken: String) throws {
        let url = try #require(SpokenInput.address(spoken, engine: .duckDuckGo))
        #expect(url == SearchEngine.duckDuckGo.searchURL(for: spoken))
    }

    @Test("A path keeps its case, since servers tell /Watch from /watch")
    func pathKeepsItsCase() throws {
        let url = try #require(SpokenInput.address("example.com/About", engine: .google))
        #expect(url.absoluteString == "https://example.com/About")
    }

    @Test("Words that are not an address become a search, as in the address bar")
    func nonAddressSearches() throws {
        let url = try #require(SpokenInput.address("weather in Istanbul", engine: .duckDuckGo))
        #expect(url == SearchEngine.duckDuckGo.searchURL(for: "weather in Istanbul"))
    }

    @Test("Nothing said opens nothing, rather than an empty search page", arguments: ["", "   ", "."])
    func emptyInputOpensNothing(spoken: String) {
        #expect(SpokenInput.address(spoken, engine: .google) == nil)
    }

    @Test("An empty search opens nothing", arguments: ["", "  \n"])
    func emptySearchOpensNothing(spoken: String) {
        #expect(SpokenInput.search(spoken, engine: .google) == nil)
    }

    @Test("A spoken search uses the chosen engine, even when the words look like an address")
    func searchUsesTheEngine() throws {
        let url = try #require(SpokenInput.search(" node.js ", engine: .bing))
        #expect(url == SearchEngine.bing.searchURL(for: "node.js"))
    }

    private struct Favorite: Equatable {
        let title: String
        let url: URL
        init(_ title: String, _ url: String) {
            self.title = title
            self.url = URL(string: url)!
        }
    }

    private let favorites = [
        Favorite("YouTube Music", "https://music.youtube.com"),
        Favorite("YouTube", "https://www.youtube.com"),
        Favorite("Hacker News", "https://news.ycombinator.com"),
        Favorite("Ekşi Sözlük", "https://eksisozluk.com"),
    ]

    private func titles(for name: String) -> [String] {
        SpokenInput.favorites(named: name, in: favorites, title: \.title, url: \.url).map(\.title)
    }

    @Test("The favourite named exactly comes first, ahead of one that only starts with the name")
    func exactNameFirst() {
        #expect(titles(for: "youtube") == ["YouTube", "YouTube Music"])
    }

    @Test(
        "Case, spaces, punctuation and accents do not stop a match",
        arguments: ["hackernews", "Hacker News.", "HACKER-NEWS"])
    func looseSpelling(spoken: String) {
        #expect(titles(for: spoken) == ["Hacker News"])
    }

    @Test("Turkish letters fold, so Siri's \"eksi sozluk\" or \"EKŞİ SÖZLÜK\" both find it")
    func turkishLettersFold() {
        #expect(titles(for: "eksi sozluk") == ["Ekşi Sözlük"])
        #expect(titles(for: "EKŞİ SÖZLÜK") == ["Ekşi Sözlük"])
    }

    @Test("A favourite is found by its site when its title is not what was said")
    func matchBySite() {
        #expect(titles(for: "ycombinator") == ["Hacker News"])
    }

    @Test("An empty or unknown name finds nothing, so Siri asks again instead of opening a wrong site")
    func noMatch() {
        #expect(titles(for: "").isEmpty)
        #expect(titles(for: "netflix").isEmpty)
    }

    // MARK: The address field (C8)

    @Test(
        "What dictation leaves in the address field becomes the address, in English and Turkish",
        arguments: [
            ("example dot com", "example.com"),
            ("Example dot com.", "example.com"),
            ("w w w example dot com", "www.example.com"),
            ("W W W dot example dot com", "www.example.com"),
            ("www dot example dot com", "www.example.com"),
            ("new york times dot com", "newyorktimes.com"),
            ("example nokta com", "example.com"),
            ("Örnek nokta com nokta tr", "örnek.com.tr"),
            ("haber sitesi nokta com nokta tr.", "habersitesi.com.tr"),
            ("İnstagram nokta com", "instagram.com"),
            ("w w w nokta example nokta com", "www.example.com"),
        ])
    func spokenFormsInTheField(spoken: String, address: String) {
        #expect(SpokenInput.typedAddress(spoken, dictated: false, engine: SearchEngine.google) == address)
    }

    @Test(
        "Dictation's capitals, full stop and spaces inside a host are cleaned only when it was dictation",
        arguments: [
            ("Example.com", "example.com"),
            ("Hacker news.com", "hackernews.com"),
            ("example .com", "example.com"),
            ("Ekşi sözlük.com", "ekşisözlük.com"),
        ])
    func dictatedLeftovers(spoken: String, address: String) {
        #expect(SpokenInput.typedAddress(spoken, dictated: true, engine: SearchEngine.google) == address)
    }

    @Test(
        "Typed text that is not in spoken form is left as typed, even when it would make an address",
        arguments: ["Example.com", "hacker news.com", "example.com", "example.com/About", "Mr. Smith"])
    func typedTextIsLeftAlone(text: String) {
        #expect(SpokenInput.typedAddress(text, dictated: false, engine: SearchEngine.google) == nil)
    }

    @Test(
        "A search stays a search, dictated or typed: the result must be an address",
        arguments: [
            "weather in Istanbul", "weather in Istanbul.", "Mr. Smith", "le point de vente",
            "connect the dot to the line",
            "what is the best example dot com", "dot com", "w w w", "3点5", "İstanbul hava durumu",
        ])
    func searchesStaySearches(text: String) {
        #expect(SpokenInput.typedAddress(text, dictated: true, engine: SearchEngine.google) == nil)
        #expect(SpokenInput.typedAddress(text, dictated: false, engine: SearchEngine.google) == nil)
    }

    @Test(
        "Voice Control's tokens, which tvOS dictation sometimes leaves, become the address",
        arguments: [
            (#"w\letter w\letter w\letter \dot next4 \dot com"#, "www.next4.com"),
            (#"example\dot com"#, "example.com"),
            (#"example .\dot com"#, "example.com"),
            (#"tv4\number \dot example"#, "tv4.example"),
        ])
    func voiceControlTokens(spoken: String, address: String) {
        #expect(SpokenInput.typedAddress(spoken, dictated: false, engine: SearchEngine.google) == address)
    }

    @Test("A full stop after a typed address is a sentence's end: the address opens without it")
    func trailingFullStopAfterAnAddress() {
        #expect(SpokenInput.typedAddress("example.com.", dictated: false, engine: SearchEngine.google) == "example.com")
    }

    @Test(
        "A change of two characters or more reads as dictation; one key at a time does not",
        arguments: [
            ("", "example dot com", true),
            ("example", "example dot com", true),
            ("examp", "example", true),
            ("exampl", "example", false),
            ("example", "exampl", false),
            ("", "e", false),
            ("example dot", "Example dot", false),
            ("example dot", "example.com", true),
        ])
    func dictatedChange(old: String, new: String, dictated: Bool) {
        #expect(SpokenInput.isDictatedChange(from: old, to: new) == dictated)
    }
}
