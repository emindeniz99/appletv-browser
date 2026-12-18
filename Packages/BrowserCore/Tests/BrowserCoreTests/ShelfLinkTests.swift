import BrowserCore
import Foundation
import Testing

/// Top Shelf items open a site through an `appletvbrowser://open?url=…` link that the extension writes and
/// the app reads. Both sides must agree, and the app must only follow links to web pages. Launchers and
/// other apps use the same links, and `appletvbrowser://search?q=…` (README, Links into the app).
@Suite struct ShelfLinkTests {
    @Test(
        "A favourite's URL survives the trip through a Top Shelf link unchanged",
        arguments: [
            "https://example.com",
            "https://www.youtube.com/watch?v=abc&t=30s",
            "http://192.168.1.10:8080/a%20b/c?x=1&y=2#frag",
        ])
    func roundTrip(string: String) throws {
        let site = try #require(URL(string: string))
        let link = try #require(ShelfLink.openLink(for: site))
        #expect(ShelfLink.target(of: link) == site)
    }

    @Test("The link uses a URL scheme the app registers, or tvOS cannot open the app from the shelf")
    func schemeIsRegisteredByTheApp() throws {
        let infoPlist = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../../../Browser/Resources/Info.plist")
            .standardized
        let data = try Data(contentsOf: infoPlist)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let types = try #require(plist["CFBundleURLTypes"] as? [[String: Any]])
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        #expect(schemes.contains(ShelfLink.urlScheme))

        let site = try #require(URL(string: "https://example.com"))
        let link = try #require(ShelfLink.openLink(for: site))
        #expect(link.scheme == ShelfLink.urlScheme)
    }

    @Test(
        "Links to anything but an http(s) page are ignored, so a crafted link cannot run script or read files",
        arguments: [
            "appletvbrowser://open?url=javascript:alert(1)",
            "appletvbrowser://open?url=file:///etc/hosts",
            "appletvbrowser://open?url=data:text/html,hi",
            "appletvbrowser://open",
            "appletvbrowser://other?url=https://example.com",
            "otherapp://open?url=https://example.com",
        ])
    func rejectsNonWebTargets(string: String) throws {
        let link = try #require(URL(string: string))
        #expect(ShelfLink.target(of: link) == nil)
    }

    @Test(
        "A search link opens the engine's results for its words, as the documented form promises launchers",
        arguments: [
            ("appletvbrowser://search?q=weather%20in%20Istanbul", "weather in Istanbul"),
            ("appletvbrowser://search?q=a%26b%3Dc", "a&b=c"),
            ("appletvbrowser://search?q=%C3%A7ay&lang=tr", "çay"),
        ])
    func searchLink(link: String, words: String) throws {
        let url = try #require(URL(string: link))
        #expect(ShelfLink.query(of: url) == words)
        let engine = SearchEngine.duckDuckGo
        #expect(ShelfLink.target(of: url, engine: engine) == engine.searchURL(for: words))
    }

    @Test(
        "A search link with no words, or a search on another scheme or host, opens nothing",
        arguments: [
            "appletvbrowser://search",
            "appletvbrowser://search?q=",
            "appletvbrowser://search?q=%20%20",
            "appletvbrowser://search?query=weather",
            "otherapp://search?q=weather",
            "appletvbrowser://find?q=weather",
        ])
    func emptySearchOpensNothing(link: String) throws {
        let url = try #require(URL(string: link))
        #expect(ShelfLink.target(of: url, engine: SearchEngine.duckDuckGo) == nil)
    }

    @Test("The engine changes nothing for an open link: launchers and Top Shelf open the same page")
    func openLinkIgnoresEngine() throws {
        let site = try #require(URL(string: "https://example.com/a?b=1"))
        let link = try #require(ShelfLink.openLink(for: site))
        #expect(ShelfLink.target(of: link, engine: SearchEngine.duckDuckGo) == site)
        #expect(ShelfLink.query(of: link) == nil)
    }
}
