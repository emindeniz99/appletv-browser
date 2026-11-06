import BrowserCore
import Foundation
import Testing

/// Top Shelf items open a site through an `appletvbrowser://open?url=…` link that the extension writes and
/// the app reads. Both sides must agree, and the app must only follow links to web pages.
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
}
