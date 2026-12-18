//
//  Feeds.swift
//  BrowserCore
//
//  The site's feed in Reader (C49): a page that advertises an RSS or Atom feed
//  (`<link rel="alternate" type="application/rss+xml">`) gets a row in the page menu, Latest from
//  This Site, that shows the feed's items as a list in Reader: each item's title as a link, its
//  date and a few lines of its summary. Nothing is subscribed to or kept: the feed is fetched when
//  the row is pressed, drawn, and gone with Reader. Why this scope and not subscriptions:
//  docs/roadmap/candidates/c49-reader-knobs.md.
//
//  Here: finding the advertised feed and deciding whether it may be fetched (`FeedDiscovery`),
//  reading it with the platform's XMLParser (`FeedParser`), and the article Reader draws from it
//  (`FeedPage`). The fetch is the app's, through `CappedFetch`.
//

import Foundation

// MARK: Finding the feed

/// A feed the page advertises and the browser may fetch.
public struct FeedLink: Equatable, Sendable {
    public var url: URL
    /// The link's own `title`, when it has one ("Example Blog » Feed").
    public var title: String?

    public init(url: URL, title: String?) {
        self.url = url
        self.title = title
    }
}

public enum FeedDiscovery {
    /// One `<link rel="alternate">` of a feed type, as the page lists it.
    public struct Found: Decodable, Equatable, Sendable {
        public var href: String
        public var type: String
        public var title: String?

        public init(href: String, type: String, title: String? = nil) {
            self.href = href
            self.type = type
            self.title = title
        }
    }

    /// The types read: RSS 2.0, Atom, and RSS 1.0 (RDF). JSON Feed is left out: XMLParser does not
    /// read it, and few sites offer it alone.
    public static let types: Set<String> = ["application/rss+xml", "application/atom+xml", "application/rdf+xml"]

    /// The page's feed links, in the order the page lists them, as JSON (`[Found]`): run in the
    /// client world, so the page cannot answer for itself. `href` is the link's resolved address.
    public static let script = """
        (function(){
          var out = [], links = document.querySelectorAll('link[rel][type][href]');
          for (var i = 0; i < links.length && out.length < 20; i++) {
            var l = links[i], rel = (' ' + l.getAttribute('rel').toLowerCase() + ' ').replace(/\\s+/g, ' ');
            if (rel.indexOf(' alternate ') < 0) { continue; }
            var type = (l.getAttribute('type') || '').toLowerCase().split(';')[0].trim();
            out.push({href: String(l.href || ''), type: type, title: l.getAttribute('title') || null});
          }
          return JSON.stringify(out);
        })();
        """

    /// The feed to offer: the first one of a type read, on the page's own site, over https, or
    /// over http when HTTPS-Only is off. WordPress and most blog engines list the site's feed
    /// before the comments' feed, so the first is the one wanted. A feed on another site is not
    /// offered: fetching it would send the browser's request to a site the viewer did not open,
    /// and Allowed Websites Only would have to judge it apart.
    public static func pick(_ found: [Found], page: URL?, httpsOnly: Bool) -> FeedLink? {
        for link in found where types.contains(link.type) {
            guard let url = URL(string: link.href), mayFetch(url, page: page, httpsOnly: httpsOnly) else { continue }
            let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            return FeedLink(url: url, title: title?.isEmpty == false ? title : nil)
        }
        return nil
    }

    /// Whether `url` may be fetched as `page`'s feed, the first address and every redirect: http
    /// or https (https only under HTTPS-Only), on the page's site.
    public static func mayFetch(_ url: URL, page: URL?, httpsOnly: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || (scheme == "http" && !httpsOnly),
            let host = url.host(percentEncoded: false), let pageHost = page?.host(percentEncoded: false)
        else { return false }
        return MediaRequest.site(of: host) == MediaRequest.site(of: pageHost)
    }
}

// MARK: Reading the feed

/// A feed, as Reader shows it.
public struct Feed: Equatable, Sendable {
    public var title: String
    public var items: [Item]

    public init(title: String, items: [Item]) {
        self.title = title
        self.items = items
    }

    public struct Item: Equatable, Sendable {
        public var title: String
        /// An http or https address; nil when the item had none, or another scheme.
        public var link: URL?
        public var date: Date?
        /// Plain text, at most `FeedParser.summaryLength` characters.
        public var summary: String

        public init(title: String, link: URL?, date: Date?, summary: String) {
            self.title = title
            self.link = link
            self.date = date
            self.summary = summary
        }
    }
}

/// Reads RSS 2.0, RSS 1.0 and Atom with the platform's XMLParser. Lenient where feeds differ
/// (namespaced or not, dates in either format, summaries in HTML), strict where a document could
/// hurt: no external entities, and no document that declares its own entities at all, which no
/// feed needs and an expansion attack does.
public enum FeedParser {
    /// The largest feed read: big feeds run to a few hundred KB.
    public static let maxBytes = 2 * 1024 * 1024
    /// The items kept, newest first as feeds list them.
    public static let maxItems = 50
    /// A summary's length, in characters: three lines of Reader's column.
    public static let summaryLength = 280

    /// The feed in `data`, its relative links read against `base`; nil when it is not a feed,
    /// declares entities, is too large, or has no item.
    public static func parse(_ data: Data, base: URL) -> Feed? {
        guard data.count <= maxBytes else { return nil }
        // `<!ENTITY` in any case, in the document's prologue or anywhere else.
        if data.range(of: Data("<!ENTITY".utf8)) != nil || data.range(of: Data("<!entity".utf8)) != nil {
            return nil
        }
        let reader = Reader(base: base)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        guard parser.parse() || !reader.items.isEmpty, reader.isFeed, !reader.items.isEmpty else { return nil }
        return Feed(title: clean(reader.feedTitle), items: reader.items)
    }

    /// Text from a feed's field: HTML tags taken out, the common entities read, spaces collapsed.
    /// The text is drawn escaped (`FeedPage`), so a tag left over shows as text and runs nothing.
    public static func clean(_ text: String) -> String {
        var text = text.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
        let entities = [
            "&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&hellip;": "…",
            "&mdash;": "—", "&ndash;": "–", "&rsquo;": "’", "&lsquo;": "‘", "&rdquo;": "”", "&ldquo;": "“",
        ]
        for (entity, character) in entities { text = text.replacingOccurrences(of: entity, with: character) }
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// `text` cut to `summaryLength` characters at a word, with an ellipsis.
    static func summary(_ text: String) -> String {
        let text = clean(text)
        guard text.count > summaryLength else { return text }
        let cut = text.prefix(summaryLength)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return word.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
    }

    /// An RFC 822 date (RSS 2.0's), with or without the weekday and seconds, or an ISO 8601 one
    /// (Atom's, Dublin Core's), with or without fractions of a second.
    public static func date(_ text: String) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime], [.withFullDate],
        ] {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = options
            if let date = iso.date(from: text) { return date }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in [
            "EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm Z",
            "EEE, d MMM yyyy HH:mm zzz", "d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz",
        ] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    /// The namespaces whose `title`, `link` and the rest are a feed's own: none (RSS 2.0), Atom,
    /// RSS 1.0, and Dublin Core for `dc:date`. A `media:title` is not the item's title.
    private static let ownNamespaces: Set<String> = [
        "", "http://www.w3.org/2005/Atom", "http://purl.org/rss/1.0/", "http://purl.org/dc/elements/1.1/",
        "http://backend.userland.com/rss2",
    ]

    /// The parser's delegate: the element path, the feed's title, the item being read.
    private final class Reader: NSObject, XMLParserDelegate {
        let base: URL
        var isFeed = false
        var feedTitle = ""
        var items: [Feed.Item] = []
        private var path: [String] = []
        private var text = ""
        private var item: (title: String, link: URL?, date: Date?, summary: String)?
        /// An Atom link with no `rel`, or `rel="alternate"`, wins over a later other one.
        private var itemHasAlternate = false

        init(base: URL) {
            self.base = base
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            let own = FeedParser.ownNamespaces.contains(namespaceURI ?? "")
            let element = own ? name : "-" + name
            if path.isEmpty, ["rss", "feed", "RDF"].contains(name) { isFeed = true }
            path.append(element)
            text = ""
            if own, ["item", "entry"].contains(name), items.count < FeedParser.maxItems {
                item = ("", nil, nil, "")
                itemHasAlternate = false
            }
            // Atom: <link href="…" rel="alternate"/>.
            if own, name == "link", item != nil, let href = attributes["href"] {
                let rel = attributes["rel"] ?? "alternate"
                if rel == "alternate" || (!itemHasAlternate && item?.link == nil) {
                    item?.link = webLink(href)
                    if rel == "alternate" { itemHasAlternate = true }
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            text += String(decoding: block, as: UTF8.self)
        }

        func parser(
            _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
        ) {
            defer {
                path.removeLast()
                text = ""
            }
            let own = FeedParser.ownNamespaces.contains(namespaceURI ?? "")
            guard own else { return }
            let parent = path.dropLast().last ?? ""
            if item != nil {
                switch (name, parent) {
                case ("title", "item"), ("title", "entry"):
                    item?.title = FeedParser.clean(text)
                case ("link", "item"):
                    if item?.link == nil { item?.link = webLink(text) }
                case ("pubDate", "item"), ("date", "item"), ("published", "entry"), ("updated", "entry"):
                    // Atom's published wins over its updated, whichever comes first.
                    if item?.date == nil || name == "published" { item?.date = FeedParser.date(text) }
                case ("description", "item"), ("summary", "entry"):
                    item?.summary = FeedParser.summary(text)
                case ("content", "entry"):
                    if item?.summary.isEmpty == true { item?.summary = FeedParser.summary(text) }
                case ("item", _), ("entry", _):
                    if let done = item, !done.title.isEmpty || done.link != nil {
                        let title = done.title.isEmpty ? (done.link?.absoluteString ?? "") : done.title
                        items.append(Feed.Item(title: title, link: done.link, date: done.date, summary: done.summary))
                    }
                    item = nil
                default:
                    break
                }
            } else if name == "title", ["channel", "feed"].contains(parent), feedTitle.isEmpty {
                feedTitle = text
            }
        }

        /// An http or https address, read against the feed's own; nil for any other scheme
        /// (`javascript:`, `data:`).
        private func webLink(_ text: String) -> URL? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let url = URL(string: trimmed, relativeTo: base)?.absoluteURL,
                let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
            else { return nil }
            return url
        }
    }
}

// MARK: What Reader draws

/// The article Reader draws for a feed: the same view, style sheet, Read Aloud and links as an
/// article's (`ReaderScript.showFeed`).
public enum FeedPage {
    /// What `ReaderScript.showFeed` takes, as Readability's article would have it.
    public struct Article: Encodable, Equatable, Sendable {
        public var title: String
        public var siteName: String
        public var content: String
        public var lang: String?

        public init(title: String, siteName: String, content: String, lang: String?) {
            self.title = title
            self.siteName = siteName
            self.content = content
            self.lang = lang
        }
    }

    /// `feed` as an article: its title, the page's site above it, and per item its title (a link
    /// when it has one), its date (`dateText` says it in the viewer's language) and its summary.
    /// Every text is escaped: a feed's titles are the site's text, never markup.
    public static func article(_ feed: Feed, site: String, dateText: (Date) -> String) -> Article {
        var html = ""
        for item in feed.items {
            let title = escape(item.title)
            let heading = item.link.map { "<a href=\"\(escape($0.absoluteString))\">\(title)</a>" } ?? title
            html += "<article><header><h2>\(heading)</h2>"
            if let date = item.date { html += "<time>\(escape(dateText(date)))</time>" }
            html += "</header>"
            if !item.summary.isEmpty { html += "<p>\(escape(item.summary))</p>" }
            html += "</article>"
        }
        return Article(title: feed.title.isEmpty ? site : feed.title, siteName: site, content: html, lang: nil)
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
