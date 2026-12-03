import Foundation
import Testing

@testable import BrowserCore

/// Bookmarks in and out through the phone (docs/remote.md, Bookmarks on the phone). The fixtures
/// are written by hand in the shape of each browser's export (no one's real bookmarks): Safari's
/// unmarked Favorites folder (here a Turkish Safari's "Favoriler") with its Reading List, Chrome's
/// outer list, `PERSONAL_TOOLBAR_FOLDER`, `ADD_DATE` and `ICON`, and a `URL name` list.
@Suite struct BookmarkFilesTests {
    private static func fixture(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private struct Row: Equatable, CustomStringConvertible {
        var title: String
        var url: String
        var favorite: Bool
        var description: String { "\(favorite ? "★" : "·") \(title) <\(url)>" }
    }

    private func rows(_ parsed: BookmarkFile.Parsed) -> [Row] {
        parsed.entries.map { Row(title: $0.title, url: $0.url.absoluteString, favorite: $0.isFavorite) }
    }

    @Test("Safari: the links directly in its Favorites folder become favourites, everything else bookmarks")
    func safari() throws {
        let parsed = BookmarkFile.parse(try Self.fixture("bookmarks-safari.html"))
        #expect(
            rows(parsed) == [
                Row(title: "Apple TV", url: "https://www.apple.com/tv/", favorite: true),
                Row(title: "YouTube", url: "https://www.youtube.com/", favorite: true),
                Row(
                    title: "Wikipedia, the free encyclopedia", url: "https://en.wikipedia.org/wiki/Main_Page",
                    favorite: true),
                // A folder in the bar is not on the bar: the TV has no folders to show it in.
                Row(title: "BBC News - Home", url: "https://www.bbc.com/news", favorite: false),
                Row(title: "Front & Centre <Daily>", url: "https://news.example/front?a=1&b=2", favorite: false),
                Row(title: "Lentil soup", url: "https://recipes.example/soup", favorite: false),
                Row(title: "A long read", url: "https://blog.example/posts/42", favorite: false),
            ], "\(rows(parsed))")
        #expect(parsed.skipped == 1, "the bookmarklet is not a web address")
        #expect(parsed.entries.allSatisfy { $0.added == nil }, "Safari writes no ADD_DATE")
    }

    @Test("Chrome: its marked bar folder gives the favourites; dates are read; icons and other schemes are not")
    func chrome() throws {
        let parsed = BookmarkFile.parse(try Self.fixture("bookmarks-chrome.html"))
        #expect(
            rows(parsed) == [
                Row(title: "YouTube", url: "https://www.youtube.com/", favorite: true),
                Row(title: "Netflix", url: "https://www.netflix.com/browse", favorite: true),
                Row(title: "Televizyon - Vikipedi", url: "https://tr.wikipedia.org/wiki/Televizyon", favorite: true),
                Row(title: "Team docs", url: "https://docs.example/team", favorite: false),
                Row(title: "YouTube again, without the slash", url: "https://www.youtube.com", favorite: false),
                // No title: the site's name, so the tile is never blank.
                Row(title: "shop.example", url: "https://shop.example/cart", favorite: false),
            ], "\(rows(parsed))")
        #expect(parsed.skipped == 1, "chrome://settings is not a web address")
        #expect(parsed.entries.first?.added == Date(timeIntervalSince1970: 1_731_024_100))
    }

    @Test("A URL list: every line a favourite, the rest of the line its name, comments and other lines left out")
    func list() throws {
        let parsed = BookmarkFile.parse(try Self.fixture("bookmarks-list.txt"))
        #expect(
            rows(parsed) == [
                Row(title: "YouTube", url: "https://www.youtube.com/", favorite: true),
                Row(title: "BBC iPlayer", url: "https://www.bbc.com/iplayer", favorite: true),
                Row(title: "Radio live", url: "http://radio.example/live", favorite: true),
                Row(title: "plain.example", url: "https://plain.example/", favorite: true),
            ], "\(rows(parsed))")
        #expect(parsed.skipped == 1, "the line that does not start with an address")
    }

    @Test("Safari's Favorites is found by its name too, and a file with no bar folder gives no favourites")
    func favoritesFolderWithoutMarks() {
        let named = BookmarkFile.parse(
            """
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <DT><H3 FOLDED>Other</H3>
            <DL><p><DT><A HREF="https://a.example/">A</A></DL><p>
            <DT><H3 FOLDED>Favorites</H3>
            <DL><p><DT><A HREF="https://b.example/">B</A></DL><p>
            """)
        #expect(named.entries.map(\.isFavorite) == [false, true])
        let flat = BookmarkFile.parse(
            #"<DL><p><DT><H3>Travel</H3><DL><p><DT><A HREF="https://c.example/">C</A></DL><p><DT><A HREF="https://d.example/">D</A></DL>"#
        )
        #expect(flat.entries.count == 2 && flat.entries.allSatisfy { !$0.isFavorite })
    }

    @Test(
        "Safari's name for Favorites in each language finds it: the file is in the exporting Mac's language",
        arguments: [
            "Favoriler", "Favoriler Çubuğu", "Favoriten", "Favoritenleiste", "Favoris", "Barre des Favoris",
            "Favoritos",
            "Barra de favoritos", "Preferiti", "Barra dei preferiti", "Preferidos", "Barra de Preferidos", "Favorieten",
            "Favorietenbalk", "Избранное", "Строка «Избранное»", "お気に入り", "お気に入りバー", "즐겨찾기", "즐겨찾기 막대",
            "个人收藏", "个人收藏栏", "FAVORİLER", "Favourites",
        ])
    func favoritesFolderInEachLanguage(name: String) {
        #expect(Self.favorites(underFolder: name) == [false, true])
    }

    @Test(
        "Only that whole name, at the top: a user's folder that contains it, or the name further down, is not the bar",
        arguments: ["Favoriten (alt)", "Meine Favoriten", "Lesezeichen", "Избранное 2", "お気に入りの店", "Preferiti vecchi"])
    func notFavoritesFolders(name: String) {
        #expect(Self.favorites(underFolder: name) == [false, false])
    }

    @Test("A folder named Favoriten inside another folder is not Safari's bar")
    func nestedFavoritesFolder() {
        let parsed = BookmarkFile.parse(
            """
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <DT><H3>Reisen</H3>
            <DL><p><DT><H3>Favoriten</H3><DL><p><DT><A HREF="https://b.example/">B</A></DL><p></DL><p>
            """)
        #expect(parsed.entries.map(\.isFavorite) == [false])
    }

    /// Which links are favourites in a file with a folder "Other" and then a top-level folder `name`,
    /// with no bar marks and no Reading List.
    private static func favorites(underFolder name: String) -> [Bool] {
        BookmarkFile.parse(
            """
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <DT><H3 FOLDED>Other</H3>
            <DL><p><DT><A HREF="https://a.example/">A</A></DL><p>
            <DT><H3 FOLDED>\(name)</H3>
            <DL><p><DT><A HREF="https://b.example/">B</A></DL><p>
            """
        ).entries.map(\.isFavorite)
    }

    @Test("Export and import give back the same bookmarks: favourites, order, titles with markup, dates")
    func roundTrip() {
        let entries = [
            BookmarkEntry(
                title: "Tom & Jerry \"<Classic>\"", url: URL(string: "https://www.youtube.com/watch?v=1&t=2")!,
                isFavorite: true, added: Date(timeIntervalSince1970: 1_731_000_000)),
            BookmarkEntry(title: "Haberler · Türkçe", url: URL(string: "https://haber.example/ğ")!, isFavorite: true),
            BookmarkEntry(
                title: "Kept, not on the start page", url: URL(string: "http://kept.example/")!, isFavorite: false),
        ]
        let html = BookmarkFile.html(entries, favoritesFolder: "Favorites")
        #expect(html.hasPrefix("<!DOCTYPE NETSCAPE-Bookmark-file-1>"), "what browsers look for")
        #expect(
            html.contains(#"PERSONAL_TOOLBAR_FOLDER="true">Favorites</H3>"#),
            "Chrome and Firefox put this folder on their bar")
        let back = BookmarkFile.parse(html)
        #expect(back.entries == entries, "\(back.entries)")
        #expect(back.skipped == 0)
    }

    @Test("At most 5,000 links are read; the rest are counted, not kept")
    func overflow() {
        let text = (0..<(BookmarkFile.maxEntries + 3)).map { "https://site\($0).example/" }.joined(separator: "\n")
        let parsed = BookmarkFile.parse(text)
        #expect(parsed.entries.count == BookmarkFile.maxEntries && parsed.overflow == 3)
    }

    @Test("Only http and https addresses with a host come in, at most 2,048 characters")
    func webAddresses() {
        for bad in [
            "javascript:alert(1)", "file:///etc/hosts", "place:sort=8", "https://", "ftp://files.example/",
            "https://example.com/" + String(repeating: "a", count: 2_100),
        ] {
            #expect(BookmarkFile.webURL(bad) == nil, "\(bad.prefix(40))")
        }
        #expect(BookmarkFile.webURL("  HTTPS://Example.com/a  ")?.absoluteString == "HTTPS://Example.com/a")
    }

    @Test("Titles: entities decoded, white space collapsed, at most 200 characters")
    func titles() {
        #expect(
            BookmarkFile.decodeEntities("a &amp; b &#39;c&#x27; &lt;d&gt; &unknown; & e")
                == "a & b 'c' <d> &unknown; & e")
        let url = URL(string: "https://www.example.com/")!
        #expect(BookmarkFile.cleanTitle("  One\n\ttwo \u{7}  three ", url: url) == "One two three")
        #expect(BookmarkFile.cleanTitle(String(repeating: "x", count: 300), url: url).count == BookmarkFile.maxTitle)
        #expect(BookmarkFile.cleanTitle(" ", url: url) == "example.com")
    }
}

/// The merge keeps the TV's bookmarks inside their share of the defaults budget with the same
/// rule the TV saves by, and never touches what is already saved.
@Suite struct BookmarkImportTests {
    /// The app's `Bookmark`, as far as its encoded size goes.
    private struct Record: Codable, Identifiable, Equatable {
        var id = UUID()
        var title: String
        var url: URL
        var isFavorite: Bool
        var dateAdded = Date()
    }

    private func make(_ entry: BookmarkEntry) -> Record {
        Record(title: entry.title, url: entry.url, isFavorite: entry.isFavorite, dateAdded: entry.added ?? Date())
    }

    private func entry(_ url: String, favorite: Bool = true) -> BookmarkEntry {
        BookmarkEntry(title: "Title of \(url)", url: URL(string: url)!, isFavorite: favorite)
    }

    @Test("An address already saved, or twice in the file, is not added again; new ones go after, in order")
    func duplicates() {
        let existing = [Record(title: "Mine", url: URL(string: "https://www.youtube.com/")!, isFavorite: true)]
        var parsed = BookmarkFile.Parsed()
        parsed.entries = [
            entry("http://youtube.com"),  // the same site as saved, as the TV's own Favorite compares
            entry("https://a.example/"),
            entry("https://b.example/", favorite: false),
            entry("https://a.example"),
        ]
        parsed.skipped = 2
        let (records, report) = BookmarkImport.merge(parsed, into: existing, url: \.url, make: make)
        #expect(records.first == existing.first, "what was saved stays as it was, first")
        #expect(records.dropFirst().map(\.url.absoluteString) == ["https://a.example/", "https://b.example/"])
        #expect(report.favorites == 1 && report.bookmarks == 1 && report.duplicates == 2 && report.skipped == 2)
        #expect(report.full == 0 && report.added == 2)
    }

    @Test("Past the share, entries are counted as full, and what is kept still fits the share as the TV saves it")
    func fullShare() {
        let share = DefaultsBudget.bookmarks
        // Bookmarks whose addresses do not compress, so the bytes fill before the count does.
        let existing = (0..<1_400).map {
            Record(
                title: String(repeating: "t", count: 35),
                url: URL(string: "https://www.example.com/\(TestText.random(150, seed: $0))")!, isFavorite: false)
        }
        var parsed = BookmarkFile.Parsed()
        parsed.entries = (0..<1_500).map { entry("https://new.example/\(TestText.random(150, seed: 10_000 + $0))") }
        parsed.overflow = 7
        let (records, report) = BookmarkImport.merge(parsed, into: existing, url: \.url, make: make, share: share)
        #expect(report.added > 0 && report.added < 1_500, "\(report)")
        #expect(report.full == 1_500 - report.added + 7, "every entry left out, and the file's overflow, is counted")
        #expect(DefaultsBudget.fits(records, in: share), "the merge's sizes agree with the rule the TV saves by")
        #expect(records.count <= share.maxItems)
        #expect(Array(records.prefix(existing.count)) == existing)
    }

    @Test("A small entry after one that does not fit is still added")
    func smallAfterLarge() {
        let share = DefaultsBudget.Share(maxItems: 10, maxBytes: 4_000, maxItemBytes: 400)
        var parsed = BookmarkFile.Parsed()
        parsed.entries = [
            entry("https://big.example/" + String(repeating: "x", count: 500)), entry("https://s.example/"),
        ]
        let (records, report) = BookmarkImport.merge(parsed, into: [Record](), url: \.url, make: make, share: share)
        #expect(records.map(\.url.host) == ["s.example"] && report.full == 1)
    }
}

@Suite struct FavoriteOrderTests {
    private struct Item: Identifiable, Equatable {
        var id: String
        var favorite: Bool
    }

    private let items = [
        Item(id: "a", favorite: true), Item(id: "x", favorite: false), Item(id: "b", favorite: true),
        Item(id: "c", favorite: true), Item(id: "y", favorite: false),
    ]

    @Test("A favourite moves among the favourites; the other bookmarks keep their places")
    func move() throws {
        let moved = try #require(FavoriteOrder.moved(items, isFavorite: \.favorite, id: "c", to: 0))
        #expect(moved.map(\.id) == ["c", "x", "a", "b", "y"])
        let down = try #require(FavoriteOrder.moved(items, isFavorite: \.favorite, id: "a", to: 1))
        #expect(down.map(\.id) == ["b", "x", "a", "c", "y"])
    }

    @Test("A place past either end is the end; an id that is not a favourite moves nothing")
    func bounds() {
        #expect(
            FavoriteOrder.moved(items, isFavorite: \.favorite, id: "a", to: 99)?.map(\.id) == ["b", "x", "c", "a", "y"])
        #expect(
            FavoriteOrder.moved(items, isFavorite: \.favorite, id: "c", to: -5)?.map(\.id) == ["c", "x", "a", "b", "y"])
        #expect(FavoriteOrder.moved(items, isFavorite: \.favorite, id: "x", to: 0) == nil)
        #expect(FavoriteOrder.moved(items, isFavorite: \.favorite, id: "gone", to: 0) == nil)
    }

    @Test("Bookmarks' own section moves the same way: the other bookmarks among their places, favourites unmoved")
    func otherBookmarks() throws {
        let moved = try #require(FavoriteOrder.moved(items, isFavorite: { !$0.favorite }, id: "y", to: 0))
        #expect(moved.map(\.id) == ["a", "y", "b", "c", "x"])
        #expect(moved.filter(\.favorite).map(\.id) == ["a", "b", "c"], "the start page's order must not change")
    }
}
