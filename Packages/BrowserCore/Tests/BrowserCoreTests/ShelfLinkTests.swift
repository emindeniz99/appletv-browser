import Foundation
import Testing

@testable import BrowserCore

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

    /// A favourite marked Open as App opens as the app from the shelf too (C32); its other links,
    /// and a crafted link, must not ask for it.
    @Test("Only a link made for an app asks for the app, and a shelf tile of an app favourite carries it")
    func appLinks() throws {
        let site = try #require(URL(string: "https://tv.example/home"))
        let app = try #require(ShelfLink.openLink(for: site, asApp: true))
        #expect(ShelfLink.target(of: app) == site)
        #expect(ShelfLink.opensAsApp(app))
        #expect(!ShelfLink.opensAsApp(try #require(ShelfLink.openLink(for: site))))
        #expect(!ShelfLink.opensAsApp(try #require(URL(string: "appletvbrowser://open?url=javascript:x&app=1"))))
        let favorites = ShelfFavorites(items: [
            ShelfFavorites.Item(title: "App", url: site, opensAsApp: true),
            ShelfFavorites.Item(title: "Site", url: try #require(URL(string: "https://news.example/"))),
        ])
        let tiles = try #require(ShelfSection.sections(favorites: favorites, watching: nil).first?.items)
        #expect(tiles.map { $0.link.map(ShelfLink.opensAsApp) } == [true, false])
        #expect(tiles.map { $0.playLink.map(ShelfLink.opensAsApp) } == [true, false])
        let carousel = ShelfCarouselItem.items(videos: [], sites: favorites.items)
        #expect(carousel.map { $0.openLink.map(ShelfLink.opensAsApp) } == [true, false])
    }
}
