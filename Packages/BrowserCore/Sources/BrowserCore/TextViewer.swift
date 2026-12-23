//
//  TextViewer.swift
//  BrowserCore
//
//  JSON and plain text answers. WebKit shows a main-frame `application/json` or `text/plain`
//  answer as one block of raw text, small and unbroken on a TV. After such a page loads, the tab
//  runs the viewer (Browser/Resources/TextViewer/text-viewer.js) in WebKit's client world: JSON
//  becomes a folded tree with Tree, Pretty and Raw buttons, and plain text wraps at a readable
//  size. The page stays WebKit's own document, so Back, the address bar, history, reload and
//  Send to Phone work as on any page. This file holds the decision: which answers get the
//  viewer, and the call the tab makes (docs/engine.md, JSON and text).
//

import Foundation

public enum TextViewer {
    /// What the viewer does with a page.
    public enum Kind: String, Equatable, Sendable {
        /// The answer says JSON: a tree, or the text with a note when it does not parse.
        case json
        /// Plain text under a `.json` name: a tree when it parses, else plain text.
        case jsonIfParses = "json-if-parses"
        /// Plain text: wrapped lines, monospace when it reads as code or a log.
        case text
    }

    /// Past this many characters the viewer leaves JSON as wrapped text, with a note: 10 million,
    /// about 10 MB. `JSON.parse` of that runs in the page's web content process, about a second
    /// on the TV, and the tree draws only the rows that are open, so the cap bounds what one
    /// parse holds in memory, not the drawing. WebKit has already drawn the raw text by then.
    public static let maximumTreeCharacters = 10_000_000

    /// Types that say JSON. `+json` (`application/ld+json`, `application/problem+json`) counts too.
    static let jsonTypes: Set<String> = ["application/json", "text/json", "application/x-json", "text/x-json"]

    /// Decides for a page's answer. A subframe is never touched: the viewer would rewrite a
    /// document another page embeds. An HTML page, whatever its text looks like, is not either:
    /// only the answer's declared type counts, never the bytes. `isOn` is Settings > Reading >
    /// Format JSON and Text: off, every answer stays as WebKit drew it.
    public static func kind(mimeType: String?, url: URL?, isMainFrame: Bool, isOn: Bool) -> Kind? {
        guard isOn, isMainFrame else { return nil }
        let type = PDFResponse.normalized(mimeType)
        if jsonTypes.contains(type) || type.hasSuffix("+json") { return .json }
        guard type == "text/plain" else { return nil }
        if url?.path.lowercased().hasSuffix(".json") == true { return .jsonIfParses }
        return .text
    }

    /// The words the viewer shows, from the app's string catalog.
    public struct Labels: Codable, Equatable, Sendable {
        public var tree: String
        public var pretty: String
        public var raw: String
        public var more: String
        public var collapse: String
        public var tooLarge: String
        public var notJSON: String

        public init(
            tree: String, pretty: String, raw: String, more: String, collapse: String, tooLarge: String,
            notJSON: String
        ) {
            self.tree = tree
            self.pretty = pretty
            self.raw = raw
            self.more = more
            self.collapse = collapse
            self.tooLarge = tooLarge
            self.notJSON = notJSON
        }
    }

    struct Configuration: Codable {
        var kind: String
        var path: String
        var maximum: Int
        var labels: Labels
    }

    /// The script the tab runs: the viewer's source, then its start with the page's kind, its
    /// address's path (a log's or a source file's extension) and the labels, as one JSON value
    /// so nothing in them can end the call. It returns the mode the page opened in, for the log.
    public static func call(source: String, kind: Kind, url: URL?, labels: Labels) -> String {
        let configuration = Configuration(
            kind: kind.rawValue, path: url?.path ?? "", maximum: maximumTreeCharacters, labels: labels)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = (try? encoder.encode(configuration)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return source + "\n;wbTextViewer(" + json + ");"
    }
}
