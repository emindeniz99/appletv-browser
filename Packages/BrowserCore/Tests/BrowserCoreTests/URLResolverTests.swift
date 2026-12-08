import BrowserCore
import Foundation
import Testing

/// The address bar is the browser's main input: each case is something a person types with the Siri Remote
/// or the iPhone keyboard, and the test says where it must take them.
@Suite struct URLResolverTests {
    @Test("A typed URL loads as written, not as a search for its text")
    func typedURLLoads() {
        let url = URLResolver.url(from: "https://example.com/a/b?x=1#top", engine: .google)
        #expect(url.absoluteString == "https://example.com/a/b?x=1#top")
    }

    @Test("Surrounding whitespace from the keyboard does not turn a URL into a search")
    func whitespaceIsTrimmed() {
        let url = URLResolver.url(from: "  https://example.com \n", engine: .google)
        #expect(url.absoluteString == "https://example.com")
    }

    @Test(
        "A bare host gets https, so people do not have to type a scheme",
        arguments: [
            ("example.com", "https://example.com"),
            ("news.ycombinator.com/item?id=1", "https://news.ycombinator.com/item?id=1"),
            ("example.com:8443/path", "https://example.com:8443/path"),
        ])
    func bareHostGetsHTTPS(input: String, expected: String) {
        #expect(URLResolver.url(from: input, engine: .google).absoluteString == expected)
    }

    @Test(
        "Local and IP addresses get http, because LAN devices rarely serve https",
        arguments: [
            ("localhost:8080", "http://localhost:8080"),
            ("192.168.1.10", "http://192.168.1.10"),
            ("10.0.0.2:3000/status", "http://10.0.0.2:3000/status"),
        ])
    func localAddressGetsHTTP(input: String, expected: String) {
        #expect(URLResolver.url(from: input, engine: .google).absoluteString == expected)
    }

    @Test(
        "A bare host tries https first and keeps the http address to fall back to; a typed scheme is kept as typed",
        arguments: [
            ("example.com/a?b=1", "https://example.com/a?b=1", "http://example.com/a?b=1"),
            ("http://example.com", "http://example.com", nil),
            ("https://example.com", "https://example.com", nil),
            ("printer.local", "http://printer.local", nil),
            ("NAS.Local:5000/web", "http://NAS.Local:5000/web", nil),
            ("192.168.1.10", "http://192.168.1.10", nil),
            ("localhost:8080", "http://localhost:8080", nil),
            ("some words", nil, nil),
        ])
    func httpsFirst(input: String, expected: String?, fallback: String?) {
        let resolution = URLResolver.resolve(input, engine: .google)
        if let expected { #expect(resolution.url.absoluteString == expected) }
        #expect(resolution.httpFallback?.absoluteString == fallback)
    }

    @Test("Only a refused connection, a timeout or a TLS failure falls back to http; a missing host does not")
    func fallbackErrors() {
        for code in [
            NSURLErrorCannotConnectToHost, NSURLErrorServerCertificateUntrusted, NSURLErrorSecureConnectionFailed,
        ] {
            #expect(URLResolver.fallsBackToHTTP(errorDomain: NSURLErrorDomain, code: code))
        }
        #expect(!URLResolver.fallsBackToHTTP(errorDomain: NSURLErrorDomain, code: NSURLErrorCannotFindHost))
        #expect(!URLResolver.fallsBackToHTTP(errorDomain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        #expect(!URLResolver.fallsBackToHTTP(errorDomain: NSURLErrorDomain, code: NSURLErrorCancelled))
        #expect(!URLResolver.fallsBackToHTTP(errorDomain: "WebKitErrorDomain", code: NSURLErrorCannotConnectToHost))
    }

    /// A NAS, a router or a home server is reached by its bare name and a port. Without the port the
    /// name is a word like any other, so it stays a search.
    @Test(
        "A device name with a port, and an IPv6 address, open over http instead of being searched",
        arguments: [
            ("nas:5000", "http://nas:5000"),
            ("raspberrypi:8080", "http://raspberrypi:8080"),
            ("homeassistant:8123/lovelace", "http://homeassistant:8123/lovelace"),
            ("NAS:5000/web", "http://NAS:5000/web"),
            ("my-box:65535", "http://my-box:65535"),
            ("[::1]:8080", "http://[::1]:8080"),
            ("[2001:db8::1]:8080/x", "http://[2001:db8::1]:8080/x"),
            ("[fe80::1]", "http://[fe80::1]"),
            // Unbracketed it cannot carry a port, and no search looks like it, so it opens too.
            ("fe80::1", "http://[fe80::1]"),
            ("2001:db8::8a2e:370:7334/status", "http://[2001:db8::8a2e:370:7334]/status"),
            ("::1", "http://[::1]"),
            // A link-local address with its zone, which the address writes as %25.
            ("fe80::1%en0", "http://[fe80::1%25en0]"),
        ])
    func lanNameWithPortOpens(input: String, expected: String) {
        let resolution = URLResolver.resolve(input, engine: .google)
        #expect(resolution.url.absoluteString == expected)
        #expect(resolution.httpFallback == nil, "a LAN device is tried over http only")
    }

    /// The rule above must not catch a search that happens to hold a colon.
    @Test(
        "A word without a port, and a search with a colon, stay searches",
        arguments: [
            "nas", "homeassistant/lovelace", "note:to self", "c++:tips", "time:10:30", "10:30", "re:invent",
            "nas:0", "nas:65536", "nas:80x", "-nas:5000", "nas-:5000", "std::vector", "[::1", "[nas]:8080",
            "[::1]x",
        ])
    func colonSearchesStaySearches(input: String) throws {
        let url = URLResolver.url(from: input, engine: .duckDuckGo)
        #expect(url.host() == "duckduckgo.com")
        #expect(try query(of: url) == ["q": input])
    }

    /// The class behind the LAN-name bug: an input the resolver opens must open the host that was typed.
    /// A rule that accepted text Foundation then read differently (a scheme, another host) would open
    /// something the user never typed.
    @Test(
        "Every typed address that opens keeps the typed host",
        arguments: [
            ("nas:5000", "nas"), ("homeassistant:8123/lovelace", "homeassistant"), ("[::1]:8080", "::1"),
            ("fe80::1", "fe80::1"), ("printer.local", "printer.local"), ("192.168.1.10:80", "192.168.1.10"),
            ("example.com:8443/path", "example.com"),
        ])
    func openedAddressKeepsTypedHost(input: String, host: String) {
        let url = URLResolver.url(from: input, engine: .google)
        #expect(url.host(percentEncoded: false)?.lowercased() == host)
        #expect(url.scheme == "http" || url.scheme == "https")
    }

    @Test(
        "Only localhost itself gets http; a public domain that merely starts with \"localhost\" keeps https",
        arguments: [
            ("localhost", "http://localhost"),
            ("LOCALHOST:3000/a", "http://LOCALHOST:3000/a"),
            ("localhost.example.com", "https://localhost.example.com"),
            ("localhostbank.com/login", "https://localhostbank.com/login"),
        ])
    func onlyLocalhostGetsHTTP(input: String, expected: String) {
        #expect(URLResolver.url(from: input, engine: .google).absoluteString == expected)
    }

    @Test("A word that starts with \"localhost\" is a search, not a plain-http address")
    func localhostPrefixedWordIsSearched() {
        #expect(URLResolver.url(from: "localhostfoo", engine: .google).host() == "www.google.com")
    }

    @Test("Plain words search with the engine chosen in Settings", arguments: SearchEngine.allCases)
    func wordsSearchWithSelectedEngine(engine: SearchEngine) throws {
        let url = URLResolver.url(from: "apple tv browser", engine: engine)
        let expected = engine.searchURL(for: "apple tv browser")
        #expect(url == expected)
        #expect(url.host() == expected.host())
        // Engines name the parameter differently (q, p, query); the words are its only value.
        #expect(try Array(query(of: url).values) == ["apple tv browser"])
    }

    @Test(
        "Input that only resembles a host is searched, not opened",
        arguments: ["3.14", "999.1.1.1", "hello world.com", "readme.m", "javascript:alert(1)"])
    func lookalikesAreSearched(input: String) throws {
        let url = URLResolver.url(from: input, engine: .duckDuckGo)
        #expect(url.host() == "duckduckgo.com")
        #expect(try query(of: url) == ["q": input])
    }

    @Test("Search text cannot add parameters or a fragment to the engine's URL")
    func searchQueryIsEncoded() throws {
        let typed = "cats&safe=off?x=1#frag"
        let url = URLResolver.url(from: typed, engine: .google)
        #expect(try query(of: url) == ["q": typed])
        #expect(url.fragment() == nil)
    }

    @Test("A plus sign is sent as %2B, since search engines read a bare + as a space")
    func plusIsEncoded() {
        let url = URLResolver.url(from: "c++ tutorial", engine: .bing)
        #expect(url.query(percentEncoded: true) == "q=c%2B%2B%20tutorial")
    }

    @Test("Hosts are shown without www., the way people say them")
    func displayHostDropsWWW() {
        #expect(URLResolver.displayHost(URL(string: "https://www.example.com/a")) == "example.com")
        #expect(URLResolver.displayHost(URL(string: "https://en.wikipedia.org")) == "en.wikipedia.org")
        #expect(URLResolver.displayHost(nil) == "")
    }

    @Test("Bookmarks and history treat http, https, www. and a trailing slash as the same page")
    func normalizedForComparison() throws {
        let a = try #require(URL(string: "http://www.Example.com/"))
        let b = try #require(URL(string: "https://example.com"))
        let other = try #require(URL(string: "https://example.com/other"))
        #expect(a.normalizedForComparison == b.normalizedForComparison)
        #expect(a.normalizedForComparison != other.normalizedForComparison)
        let shouting = try #require(URL(string: "HTTPS://WWW.EXAMPLE.COM/other"))
        #expect(shouting.normalizedForComparison == other.normalizedForComparison, "scheme and host ignore case")
    }

    /// docs/bugs/2026-12-07-address-case-merges-pages.md: Wikipedia's Red_Dwarf (the TV series) and
    /// Red_dwarf (the star) are two articles. A key that lowered the path made one a bookmark of the
    /// other, and History kept one row for both.
    @Test(
        "Addresses that differ in the case of the path, query or fragment are different pages",
        arguments: [
            ("https://en.wikipedia.org/wiki/Red_Dwarf", "https://en.wikipedia.org/wiki/Red_dwarf"),
            ("https://www.youtube.com/watch?v=AbCdEf", "https://www.youtube.com/watch?v=abcdef"),
            ("https://example.com/Docs/", "https://example.com/docs"),
            ("https://example.com/a#Intro", "https://example.com/a#intro"),
            ("https://user@Example.com/A", "https://user@example.com/a"),
        ])
    func pathCaseKeepsPagesApart(first: String, second: String) throws {
        let a = try #require(URL(string: first))
        let b = try #require(URL(string: second))
        #expect(a.normalizedForComparison != b.normalizedForComparison)
    }

    /// The key is what every store compares by (bookmarks, history, Save for Later, video positions),
    /// so it must ignore exactly what does not change the page: the scheme's and host's case, http
    /// against https, `www.` and a trailing slash. Everything else is kept byte for byte.
    @Test(
        "The comparison key lowers only the scheme and the host",
        arguments: [
            ("HTTPS://Example.COM/Path/To?Q=Yes#Top", "example.com/Path/To?Q=Yes#Top"),
            ("http://WWW.Example.com:8080/A/", "example.com:8080/A"),
            ("https://User:Pw@Example.com/A", "User:Pw@example.com/A"),
            ("http://[2001:DB8::1]:8080/X", "[2001:db8::1]:8080/X"),
            ("ABOUT:Blank", "about:Blank"),
            ("file:///Users/Shared/A.pdf", "file:///Users/Shared/A.pdf"),
        ])
    func keyLowersOnlySchemeAndHost(address: String, key: String) {
        #expect(URL.normalizedForComparison(address) == key)
    }

    /// Words that look like hosts ("node.js", "tv.show") open as addresses and fail. The user
    /// should be offered a search for exactly what they typed, but only when the host is missing
    /// or unreachable: a page that loaded with an error, or a search that failed, gets no offer.
    @Test("A typed address whose host cannot be found or reached offers a search for the typed text")
    func searchOffer() {
        let engine = SearchEngine.default
        let notFound = NSURLErrorCannotFindHost
        #expect(
            URLResolver.searchOffer(for: " node.js ", engine: engine, errorDomain: NSURLErrorDomain, code: notFound)
                == "node.js")
        #expect(
            URLResolver.searchOffer(
                for: "http://intranet.example/x", engine: engine, errorDomain: NSURLErrorDomain,
                code: NSURLErrorCannotConnectToHost) == "http://intranet.example/x")
        #expect(
            URLResolver.searchOffer(
                for: "example.com", engine: engine, errorDomain: NSURLErrorDomain,
                code: NSURLErrorServerCertificateUntrusted) == nil, "a TLS failure is not a missing site")
        #expect(
            URLResolver.searchOffer(
                for: "example.com", engine: engine, errorDomain: NSURLErrorDomain,
                code: NSURLErrorNotConnectedToInternet)
                == nil, "offline, a search fails too")
        #expect(
            URLResolver.searchOffer(for: "cheap flights", engine: engine, errorDomain: NSURLErrorDomain, code: notFound)
                == nil, "it was a search already")
        #expect(
            URLResolver.searchOffer(for: "node.js", engine: engine, errorDomain: "WebKitErrorDomain", code: notFound)
                == nil)
    }

    /// The decoded query items, so a test reads what the search engine will receive.
    private func query(of url: URL) throws -> [String: String] {
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }
}
