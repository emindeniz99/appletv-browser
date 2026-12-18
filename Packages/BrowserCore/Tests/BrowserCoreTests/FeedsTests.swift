import BrowserCore
import Foundation
import Testing

/// The site's feed in Reader (C49). The feed is the site's text drawn in the browser's own view,
/// so the tests hold three things: the right feed is offered and only one the browser may fetch,
/// the common feed formats read the same, and nothing in a feed becomes markup or a script.
@Suite struct FeedsTests {
    private let base = URL(string: "https://blog.example/feed.xml")!

    // MARK: Which feed is offered

    @Test("The first RSS or Atom feed the page lists is offered, with its title")
    func firstFeed() {
        let found = [
            FeedDiscovery.Found(href: "https://blog.example/style.css", type: "text/css"),
            FeedDiscovery.Found(href: "https://blog.example/feed.json", type: "application/feed+json"),
            FeedDiscovery.Found(
                href: "https://blog.example/feed/", type: "application/rss+xml", title: " Blog » Feed "),
            FeedDiscovery.Found(href: "https://blog.example/comments/feed/", type: "application/rss+xml"),
        ]
        let link = FeedDiscovery.pick(found, page: URL(string: "https://blog.example/"), httpsOnly: false)
        #expect(link == FeedLink(url: URL(string: "https://blog.example/feed/")!, title: "Blog » Feed"))
        let atom = [FeedDiscovery.Found(href: "https://blog.example/atom", type: "application/atom+xml", title: "")]
        #expect(
            FeedDiscovery.pick(atom, page: URL(string: "https://blog.example/"), httpsOnly: false)?.title == nil,
            "an empty title is no title")
    }

    @Test("A feed on another site is never offered; one on a subdomain of the page's site is")
    func sameSiteOnly() {
        let page = URL(string: "https://www.blog.example/post")
        let other = [FeedDiscovery.Found(href: "https://feeds.tracker.example/blog", type: "application/rss+xml")]
        #expect(FeedDiscovery.pick(other, page: page, httpsOnly: false) == nil)
        let sub = [FeedDiscovery.Found(href: "https://feeds.blog.example/all", type: "application/rss+xml")]
        #expect(FeedDiscovery.pick(sub, page: page, httpsOnly: false) != nil)
        #expect(!FeedDiscovery.mayFetch(URL(string: "https://feeds.tracker.example/x")!, page: page, httpsOnly: false))
        #expect(!FeedDiscovery.mayFetch(URL(string: "https://blog.example/x")!, page: nil, httpsOnly: false))
    }

    @Test("HTTPS-Only keeps a plain-http feed out, and no scheme but http and https is ever fetched")
    func schemes() {
        let page = URL(string: "http://blog.example/")
        let plain = URL(string: "http://blog.example/feed")!
        #expect(FeedDiscovery.mayFetch(plain, page: page, httpsOnly: false))
        #expect(!FeedDiscovery.mayFetch(plain, page: page, httpsOnly: true))
        #expect(FeedDiscovery.mayFetch(URL(string: "https://blog.example/feed")!, page: page, httpsOnly: true))
        #expect(!FeedDiscovery.mayFetch(URL(string: "file://blog.example/feed")!, page: page, httpsOnly: false))
        #expect(!FeedDiscovery.mayFetch(URL(string: "ftp://blog.example/feed")!, page: page, httpsOnly: false))
    }

    // MARK: Reading the formats

    @Test("RSS 2.0: the channel's title, each item's title, link, date and summary, HTML taken out")
    func rss2() throws {
        let xml = """
            <?xml version="1.0"?>
            <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
            <channel><title>Lighthouse Notes</title><link>https://blog.example/</link>
            <image><title>Logo title</title><url>https://blog.example/logo.png</url></image>
            <item><title>The oldest tower</title><link>/towers/oldest</link>
              <media:title>Not the title</media:title>
              <pubDate>Tue, 15 Dec 2026 09:30:00 +0000</pubDate>
              <description>&lt;p&gt;Built of &lt;b&gt;local&lt;/b&gt; stone &amp;amp; oil lamps.&lt;/p&gt;</description></item>
            <item><title><![CDATA[Keepers & logbooks]]></title><link>https://blog.example/keepers</link>
              <pubDate>Mon, 14 Dec 2026 18:00 GMT</pubDate></item>
            </channel></rss>
            """
        let feed = try #require(FeedParser.parse(Data(xml.utf8), base: base))
        #expect(feed.title == "Lighthouse Notes", "the image's title is not the channel's")
        #expect(feed.items.count == 2)
        let first = feed.items[0]
        #expect(first.title == "The oldest tower", "a media:title is not the item's")
        #expect(
            first.link == URL(string: "https://blog.example/towers/oldest"), "a relative link reads against the feed")
        #expect(first.date == Date(timeIntervalSince1970: 1_797_327_000))
        #expect(first.summary == "Built of local stone & oil lamps.")
        #expect(feed.items[1].title == "Keepers & logbooks")
        #expect(feed.items[1].date == Date(timeIntervalSince1970: 1_797_271_200))
    }

    @Test("Atom: the alternate link wins over others, published over updated, summary or content")
    func atom() throws {
        let xml = """
            <feed xmlns="http://www.w3.org/2005/Atom"><title type="html">Notes &amp;amp; More</title>
            <entry><title>Lenses</title>
              <link rel="replies" href="https://blog.example/lenses#comments"/>
              <link href="https://blog.example/lenses"/>
              <updated>2026-12-16T10:00:00Z</updated><published>2026-12-15T08:00:00.250Z</published>
              <content type="html">&lt;p&gt;How a lens turns.&lt;/p&gt;</content>
              <source><title>Another feed</title></source></entry>
            </feed>
            """
        let feed = try #require(FeedParser.parse(Data(xml.utf8), base: base))
        #expect(feed.title == "Notes & More")
        let entry = try #require(feed.items.first)
        #expect(entry.title == "Lenses", "a source's title is not the entry's")
        #expect(entry.link == URL(string: "https://blog.example/lenses"))
        #expect(entry.date == Date(timeIntervalSince1970: 1_797_321_600.25))
        #expect(entry.summary == "How a lens turns.")
    }

    @Test("RSS 1.0 (RDF), with Dublin Core's date, reads as well")
    func rss1() throws {
        let xml = """
            <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/"
              xmlns:dc="http://purl.org/dc/elements/1.1/">
            <channel rdf:about="https://blog.example/"><title>Old style</title></channel>
            <item rdf:about="https://blog.example/a"><title>An item</title><link>https://blog.example/a</link>
              <dc:date>2026-12-01</dc:date></item>
            </rdf:RDF>
            """
        let feed = try #require(FeedParser.parse(Data(xml.utf8), base: base))
        #expect(feed.title == "Old style")
        #expect(feed.items.map(\.title) == ["An item"])
        #expect(feed.items[0].date == Date(timeIntervalSince1970: 1_796_083_200))
    }

    @Test("Not a feed, a feed with no item, and a page of HTML read as nothing")
    func notFeeds() {
        let empty = "<rss><channel><title>Nothing yet</title></channel></rss>"
        #expect(FeedParser.parse(Data(empty.utf8), base: base) == nil)
        #expect(
            FeedParser.parse(Data("<html><body><item><title>x</title></item></body></html>".utf8), base: base) == nil)
        #expect(FeedParser.parse(Data("not xml at all".utf8), base: base) == nil)
    }

    /// A document that declares its own entities can expand a few bytes into gigabytes (the
    /// "billion laughs"), and an external one reads a file or an address. No feed needs either.
    @Test("A feed that declares entities is refused before it is read")
    func entities() {
        let bomb = """
            <?xml version="1.0"?><!DOCTYPE rss [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;">]>
            <rss><channel><title>&b;</title><item><title>&b;</title></item></channel></rss>
            """
        #expect(FeedParser.parse(Data(bomb.utf8), base: base) == nil)
        let external = """
            <?xml version="1.0"?><!DOCTYPE rss [<!entity x SYSTEM "file:///etc/passwd">]>
            <rss><channel><item><title>&x;</title></item></channel></rss>
            """
        #expect(FeedParser.parse(Data(external.utf8), base: base) == nil)
    }

    @Test("A link that is not http or https is dropped; the item stays, as text")
    func unsafeLinks() throws {
        let xml = """
            <rss><channel><title>T</title>
            <item><title>Click me</title><link>javascript:alert(1)</link></item>
            <item><title>Data</title><link>data:text/html,hi</link></item>
            </channel></rss>
            """
        let feed = try #require(FeedParser.parse(Data(xml.utf8), base: base))
        #expect(feed.items.map(\.title) == ["Click me", "Data"])
        #expect(feed.items.allSatisfy { $0.link == nil })
    }

    @Test("At most 50 items, and a long summary is cut at a word with an ellipsis")
    func limits() throws {
        let long = String(repeating: "lighthouse ", count: 60)
        let items = (1...60).map { "<item><title>Item \($0)</title><description>\(long)</description></item>" }
        let xml = "<rss><channel><title>T</title>" + items.joined() + "</channel></rss>"
        let feed = try #require(FeedParser.parse(Data(xml.utf8), base: base))
        #expect(feed.items.count == FeedParser.maxItems)
        #expect(feed.items.last?.title == "Item 50")
        let summary = try #require(feed.items.first?.summary)
        #expect(summary.count <= FeedParser.summaryLength + 1)
        #expect(summary.hasSuffix("lighthouse…"))
        let huge = Data(count: FeedParser.maxBytes + 1)
        #expect(FeedParser.parse(huge, base: base) == nil)
    }

    @Test("Dates in RSS's and Atom's formats read; anything else is no date")
    func dates() {
        #expect(FeedParser.date("Tue, 15 Dec 2026 09:30:00 +0000") == Date(timeIntervalSince1970: 1_797_327_000))
        #expect(FeedParser.date("15 Dec 2026 09:30:00 GMT") == Date(timeIntervalSince1970: 1_797_327_000))
        #expect(FeedParser.date(" 2026-12-15T09:30:00Z\n") == Date(timeIntervalSince1970: 1_797_327_000))
        #expect(FeedParser.date("2026-12-15T10:30:00+01:00") == Date(timeIntervalSince1970: 1_797_327_000))
        #expect(FeedParser.date("yesterday") == nil)
    }

    // MARK: What Reader draws

    @Test("Every text of the feed is escaped: a title with markup shows as text and runs nothing")
    func escaped() throws {
        let feed = Feed(
            title: "<script>alert(1)</script>",
            items: [
                Feed.Item(
                    title: "<img src=x onerror=alert(1)>", link: URL(string: "https://blog.example/a?b=1&c=\"2\""),
                    date: Date(timeIntervalSince1970: 0), summary: "1 < 2 & 3 > 2"),
                Feed.Item(title: "No link", link: nil, date: nil, summary: ""),
            ])
        let article = FeedPage.article(feed, site: "blog.example") { _ in "1 Jan 1970" }
        #expect(article.title == "<script>alert(1)</script>", "the title goes in as text (textContent)")
        #expect(article.siteName == "blog.example")
        #expect(!article.content.contains("<img"), "\(article.content)")
        #expect(article.content.contains("&lt;img src=x onerror=alert(1)&gt;"))
        #expect(article.content.contains("href=\"https://blog.example/a?b=1&amp;c=%222%22\""))
        #expect(article.content.contains("<time>1 Jan 1970</time>"))
        #expect(article.content.contains("<p>1 &lt; 2 &amp; 3 &gt; 2</p>"))
        #expect(article.content.contains("<h2>No link</h2>"), "an item with no link is a heading with no link")
    }

    @Test("A feed with no title of its own is titled by the page's site")
    func untitled() {
        let feed = Feed(title: "", items: [Feed.Item(title: "A", link: nil, date: nil, summary: "")])
        #expect(FeedPage.article(feed, site: "blog.example") { _ in "" }.title == "blog.example")
    }
}
