import BrowserCore
import Foundation
import Testing

/// A favourite on a TV start page is a tile seen from across the room: it should carry the large icon the site
/// draws for home screens, not a 16-pixel favicon. The manifest is the site's own statement of that icon, so the
/// browser picks the one a home screen would, reads it only from the page's own origin, keeps what it stores in the
/// bookmark small enough that 1,500 favourites still fit their share of UserDefaults, and never loses a favourite
/// to make room for an icon.
@Suite struct WebAppManifestTests {
    private let page = URL(string: "https://app.example.com/home")!
    private let manifestURL = URL(string: "https://app.example.com/static/manifest.json")!

    private func manifest(_ json: String) -> WebAppManifest? { WebAppManifest.parse(Data(json.utf8)) }

    @Test("Name, short name, theme colour and icons are read; a field of the wrong type is skipped, not fatal")
    func parse() throws {
        let read = try #require(
            manifest(
                """
                {"name": "Example Application", "short_name": " Example ", "theme_color": "#0a5c36",
                 "icons": [{"src": "/a.png", "sizes": "512x512", "purpose": "any"}, {"sizes": "1x1"}, "junk",
                           {"src": "b.png", "sizes": 48}]}
                """))
        #expect(read.name == "Example Application")
        #expect(read.shortName == "Example")
        #expect(read.themeColor == SiteColor(hex: "#0a5c36"))
        #expect(read.icons.map(\.src) == ["/a.png", "b.png"])
        #expect(read.icons.last?.sizes == "")
        let odd = try #require(manifest(#"{"name": 5, "theme_color": "rebeccapurple", "icons": {}}"#))
        #expect(odd.name == nil && odd.themeColor == nil && odd.icons.isEmpty)
        #expect(manifest("[1, 2]") == nil)
        #expect(manifest("not json") == nil)
        #expect(WebAppManifest.parse(Data(count: WebAppManifest.maxBytes + 1)) == nil)
    }

    @Test("Only a manifest on the page's own origin is fetched")
    func sameOrigin() {
        #expect(WebAppManifest.mayFetch(manifestURL, for: page))
        #expect(!WebAppManifest.mayFetch(URL(string: "https://cdn.example.com/manifest.json")!, for: page))
        #expect(!WebAppManifest.mayFetch(URL(string: "http://app.example.com/manifest.json")!, for: page))
        #expect(!WebAppManifest.mayFetch(URL(string: "https://app.example.com:8443/m.json")!, for: page))
        #expect(!WebAppManifest.mayFetch(URL(string: "data:application/json,{}")!, for: page))
    }

    @Test("A square icon of 192 or more wins, 'any' before 'maskable', then touch icons, then smaller ones")
    func ranking() throws {
        let read = try #require(
            manifest(
                """
                {"icons": [
                  {"src": "small-48.png", "sizes": "48x48"},
                  {"src": "mid-144.png", "sizes": "144x144"},
                  {"src": "mask-512.png", "sizes": "512x512", "purpose": "maskable"},
                  {"src": "wide.png", "sizes": "620x300"},
                  {"src": "logo.svg", "sizes": "any", "type": "image/svg+xml"},
                  {"src": "mono-512.png", "sizes": "512x512", "purpose": "monochrome"},
                  {"src": "any-192.png", "sizes": "192x192"},
                  {"src": "both-1024.png", "sizes": "1024x1024", "purpose": "maskable any"},
                  {"src": "http://app.example.com/insecure-512.png", "sizes": "512x512"}
                ]}
                """))
        let touch = [
            DeclaredIcon(href: "https://app.example.com/touch.png", rel: "apple-touch-icon"),
            DeclaredIcon(href: "https://app.example.com/favicon.ico", rel: "icon", sizes: "32x32"),
        ]
        let names = read.tileIconCandidates(manifestURL: manifestURL, page: page, touchIcons: touch)
            .map(\.lastPathComponent)
        // "any": the smallest at or above 256 first (1024 beats 192, which is under what a tile keeps).
        #expect(names == ["both-1024.png", "any-192.png", "mask-512.png", "touch.png", "wide.png", "mid-144.png"])
    }

    @Test("Manifest icons resolve against the manifest, touch icons against the page")
    func resolving() throws {
        let read = try #require(manifest(#"{"icons": [{"src": "icons/i.png", "sizes": "512x512"}]}"#))
        let urls = read.tileIconCandidates(
            manifestURL: manifestURL, page: page,
            touchIcons: [DeclaredIcon(href: "t.png", rel: "apple-touch-icon", sizes: "180x180")])
        #expect(
            urls.map(\.absoluteString) == [
                "https://app.example.com/static/icons/i.png", "https://app.example.com/t.png",
            ])
        // No manifest: the touch icon alone.
        #expect(
            WebAppManifest().tileIconCandidates(
                manifestURL: nil, page: page, touchIcons: [DeclaredIcon(href: "t.png", rel: "apple-touch-icon")]
            ).count == 1)
    }

    @Test("The tile name is the short name, else the name, cut to 30 characters")
    func tileName() {
        #expect(WebAppManifest(name: "Long Name", shortName: "Short").tileName == "Short")
        #expect(WebAppManifest(name: "Long Name").tileName == "Long Name")
        #expect(WebAppManifest().tileName == nil)
        let long = String(repeating: "a", count: 80)
        #expect(WebAppManifest(name: long).tileName?.count == FavoriteIcon.maxNameLength)
        #expect(FavoriteIcon(file: "0123456789abcdef", name: long).name?.count == FavoriteIcon.maxNameLength)
    }

    @Test("A favourite takes the icon read on any page of its own origin, and no other")
    func applies() {
        let favorite = URL(string: "https://www.bbc.com/news")!
        #expect(FavoriteIcon.applies(to: favorite, page: URL(string: "https://www.bbc.com/sport/football")!))
        #expect(!FavoriteIcon.applies(to: favorite, page: URL(string: "https://bbc.com/news")!))
        #expect(!FavoriteIcon.applies(to: favorite, page: URL(string: "http://www.bbc.com/news")!))
        #expect(!FavoriteIcon.applies(to: favorite, page: URL(string: "https://www.bbc.com.evil.test/")!))
    }

    /// The bookmark record of `BrowserApp`'s LibraryStore, as it is encoded.
    private struct Bookmark: Codable {
        var id = UUID()
        var title: String
        var url: URL
        var isFavorite = true
        var dateAdded = Date()
        var icon: FavoriteIcon?
    }

    private func typical(_ n: Int) -> Bookmark {
        Bookmark(
            title: "Bookmark \(n) with a typical title",
            url: URL(string: "https://www.example\(n).com/section/article-with-a-long-slug?id=\(n)")!)
    }

    @Test("An icon adds about 60 bytes to a favourite, and nothing when it has none")
    func recordSize() throws {
        let encoder = JSONEncoder()
        var mark = typical(1)
        let plain = try encoder.encode(mark).count
        mark.icon = FavoriteIcon(file: "0123456789abcdef", color: "#0a5c36", name: "Example")
        let with = try encoder.encode(mark).count
        #expect(with - plain <= 70)
        // With the longest name, a favourite stays far below the per-item cap.
        mark.icon?.name = String(repeating: "ş", count: 80)
        #expect(try encoder.encode(mark).count < DefaultsBudget.bookmarks.maxItemBytes)
        mark.icon = nil
        #expect(try encoder.encode(mark).count == plain)
    }

    @Test("An icon that would push the favourites past their share is not added; no favourite is dropped for it")
    func budget() {
        // Favourites up to the byte share, less three: room for a few icons.
        let long = (0..<3_000).map { n -> Bookmark in
            var mark = typical(n)
            // Titles that do not compress, so the share's bytes fill before its count.
            mark.title = TestText.random(150, seed: n)
            return mark
        }
        var marks = DefaultsBudget.trimmed(long, to: DefaultsBudget.bookmarks)
        #expect(marks.count < long.count)
        marks.removeLast(3)
        let count = marks.count
        #expect(DefaultsBudget.fits(marks, in: DefaultsBudget.bookmarks))
        // Give icons until the share is full: the last change that fits is kept, the next refused.
        var added = 0
        for index in marks.indices {
            var changed = marks
            // An icon that does not compress either, so a few use up the room.
            changed[index].icon = FavoriteIcon(
                file: TestText.random(16, seed: index), color: "#0a5c36", name: TestText.random(30, seed: -index))
            guard DefaultsBudget.fits(changed, in: DefaultsBudget.bookmarks) else { break }
            marks = changed
            added += 1
        }
        #expect(added > 0 && added < count)
        #expect(marks.count == count)
        #expect(DefaultsBudget.fits(marks, in: DefaultsBudget.bookmarks))
    }

    @Test("The icon folder keeps one file per distinct image, refuses odd names, and prunes what no favourite uses")
    func cache() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wb-favicons-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = FavoriteIconCache(directory: folder)
        let a = cache.store(Data("png a".utf8))
        let b = cache.store(Data("png b".utf8))
        #expect(a.count == 16 && a != b)
        #expect(cache.store(Data("png a".utf8)) == a)
        #expect(cache.data(file: a) == Data("png a".utf8))
        #expect(cache.data(file: "../../etc/passwd") == nil)
        cache.prune(keeping: [b])
        #expect(cache.data(file: a) == nil)
        #expect(cache.data(file: b) == Data("png b".utf8))
    }
}
