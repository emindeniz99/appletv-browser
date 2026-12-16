import BrowserCore
import Foundation
import Testing

/// Site icons used to come from Google's favicon service, which told Google every site on the start page,
/// in the bookmarks and in history. These tests hold the replacement to its promise: icons come from the
/// site itself, never over a weaker connection than the page, and stay in a cache the app can empty.
@Suite struct FaviconSourceTests {
    @Test("Icons are looked for on the page's own site, never on a third-party favicon service")
    func candidatesStayOnTheSite() throws {
        let page = try #require(URL(string: "https://news.example.com/a/b?q=1"))
        let urls = FaviconSource.candidates(for: page).map(\.absoluteString)
        #expect(
            urls == [
                "https://news.example.com/apple-touch-icon.png",
                "https://news.example.com/favicon.ico",
            ])
    }

    @Test("A LAN page keeps its scheme and port, so a device's own icon loads from the device")
    func lanOriginIsKept() throws {
        let page = try #require(URL(string: "http://192.168.1.10:8080/status"))
        #expect(
            FaviconSource.candidates(for: page).first?.absoluteString == "http://192.168.1.10:8080/apple-touch-icon.png"
        )
        #expect(FaviconSource.siteKey(for: page) == "http://192.168.1.10:8080")
    }

    @Test("The icon the page declares is tried first")
    func declaredIconComesFirst() throws {
        let page = try #require(URL(string: "https://github.com/login"))
        let declared = try #require(URL(string: "https://github.githubassets.com/favicons/favicon.png"))
        #expect(FaviconSource.candidates(for: page, declared: declared).first == declared)
    }

    @Test(
        "Pages that are not web pages have no icon to fetch",
        arguments: ["about:blank", "data:text/html,hi", "file:///etc/hosts", "appletvbrowser://open?url=x"])
    func nonWebPagesFetchNothing(string: String) throws {
        let page = try #require(URL(string: string))
        #expect(FaviconSource.candidates(for: page).isEmpty)
        #expect(FaviconSource.siteKey(for: page) == nil)
    }

    @Test("One cache entry per site: different pages and letter case share it, other ports do not")
    func siteKeyIsTheOrigin() throws {
        let a = try #require(URL(string: "https://Example.com/one"))
        let b = try #require(URL(string: "https://example.com/two?x=1"))
        let other = try #require(URL(string: "https://example.com:8443/"))
        #expect(FaviconSource.siteKey(for: a) == FaviconSource.siteKey(for: b))
        #expect(FaviconSource.siteKey(for: a) != FaviconSource.siteKey(for: other))
    }

    @Test("An Apple touch icon wins over a larger plain icon, because it is drawn for a home screen")
    func touchIconWins() throws {
        let page = try #require(URL(string: "https://example.com/"))
        let icons = [
            DeclaredIcon(href: "https://example.com/icon-512.png", rel: "icon", sizes: "512x512"),
            DeclaredIcon(href: "https://example.com/touch.png", rel: "apple-touch-icon", sizes: "180x180"),
            DeclaredIcon(href: "https://example.com/small.png", rel: "shortcut icon", sizes: "16x16 32x32"),
        ]
        #expect(FaviconSource.bestDeclaredIcon(icons, pageURL: page)?.absoluteString == "https://example.com/touch.png")
        // Without a touch icon, the largest plain one.
        #expect(
            FaviconSource.bestDeclaredIcon([icons[2], icons[0]], pageURL: page)?.absoluteString
                == "https://example.com/icon-512.png")
    }

    @Test(
        "Declared icons the app cannot or must not load are skipped",
        arguments: [
            DeclaredIcon(href: "https://example.com/logo.svg", rel: "icon"),
            DeclaredIcon(href: "https://example.com/logo", rel: "icon", type: "image/svg+xml"),
            DeclaredIcon(href: "http://example.com/plain.png", rel: "icon"),
            DeclaredIcon(href: "data:image/png;base64,AAAA", rel: "icon"),
            DeclaredIcon(href: "https://example.com/style.css", rel: "stylesheet"),
        ])
    func unusableIconsAreSkipped(icon: DeclaredIcon) throws {
        let page = try #require(URL(string: "https://example.com/"))
        #expect(FaviconSource.bestDeclaredIcon([icon], pageURL: page) == nil)
    }

    @Test("The page script's JSON decodes into declared icons")
    func decodesPageScriptJSON() throws {
        let json = #"[{"href":"https://example.com/t.png","rel":"apple-touch-icon","sizes":"","type":""}]"#
        let icons = try JSONDecoder().decode([DeclaredIcon].self, from: Data(json.utf8))
        #expect(icons == [DeclaredIcon(href: "https://example.com/t.png", rel: "apple-touch-icon")])
    }
}

@Suite struct FaviconDiskCacheTests {
    private func makeCache(limit: Int = 200) -> FaviconDiskCache {
        FaviconDiskCache(
            directory: FileManager.default.temporaryDirectory.appending(path: "favicons-\(UUID().uuidString)"),
            limit: limit)
    }

    @Test("A stored icon comes back for its site and only for its site")
    func storesPerSite() {
        let cache = makeCache()
        defer { cache.removeAll() }
        cache.store(Data([1, 2, 3]), forSite: "https://a.example")
        #expect(cache.data(forSite: "https://a.example") == Data([1, 2, 3]))
        #expect(cache.data(forSite: "https://b.example") == nil)
    }

    @Test("File names do not spell out the sites, so the folder is not a second history")
    func fileNamesAreHashed() {
        let cache = makeCache()
        let name = cache.fileURL(forSite: "https://secret.example").lastPathComponent
        #expect(!name.contains("secret"))
        #expect(name.hasSuffix(".png"))
    }

    @Test("Clearing website data empties the cache completely")
    func removeAllEmptiesIt() {
        let cache = makeCache()
        cache.store(Data([1]), forSite: "https://a.example")
        cache.store(Data([2]), forSite: "https://b.example")
        cache.removeAll()
        #expect(cache.data(forSite: "https://a.example") == nil)
        #expect(!FileManager.default.fileExists(atPath: cache.directory.path(percentEncoded: false)))
    }

    /// A file name is the SHA-256 of a site, which anyone can compute from a list of sites, so the
    /// folder told which sites were visited after Clear History had removed them
    /// (docs/bugs/2026-12-17-site-icons-outlive-clear-history.md).
    @Test("Clearing history keeps only the icons of the sites asked for, and nothing else in the folder")
    func removeAllKeeping() throws {
        let cache = makeCache()
        defer { cache.removeAll() }
        for site in ["https://favourite.example", "https://visited.example", "http://visited.example:8080"] {
            cache.store(Data([1]), forSite: site)
        }
        try Data([7]).write(to: cache.directory.appending(path: "stray.png"))
        let kept = Set(["https://favourite.example", "https://never-fetched.example"])
        cache.removeAll(keeping: kept)
        #expect(cache.data(forSite: "https://favourite.example") == Data([1]))
        #expect(cache.data(forSite: "https://visited.example") == nil)
        #expect(cache.data(forSite: "http://visited.example:8080") == nil)
        let left = try FileManager.default.contentsOfDirectory(atPath: cache.directory.path(percentEncoded: false))
        #expect(left == [cache.fileURL(forSite: "https://favourite.example").lastPathComponent])
        // Nothing kept: the folder empties.
        cache.removeAll(keeping: [])
        #expect(cache.data(forSite: "https://favourite.example") == nil)
    }

    @Test("A bookmark's address keeps its site's icon: the key is the page's origin")
    func keysOfBookmarks() {
        let pages = [URL(string: "https://www.example.com/watch?v=1")!, URL(string: "about:blank")!]
        #expect(Set(pages.compactMap(FaviconSource.siteKey)) == ["https://www.example.com"])
    }

    @Test("The cache stays small: past its limit the oldest icons go first")
    func prunesOldest() throws {
        let cache = makeCache(limit: 2)
        defer { cache.removeAll() }
        for (index, site) in ["https://old.example", "https://mid.example"].enumerated() {
            cache.store(Data([UInt8(index)]), forSite: site)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: Double(index - 10) * 60)],
                ofItemAtPath: cache.fileURL(forSite: site).path(percentEncoded: false))
        }
        cache.store(Data([9]), forSite: "https://new.example")
        #expect(cache.data(forSite: "https://old.example") == nil)
        #expect(cache.data(forSite: "https://mid.example") != nil)
        #expect(cache.data(forSite: "https://new.example") != nil)
    }
}
