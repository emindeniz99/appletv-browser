//
//  ExtensionStyleSheets.swift
//  BrowserCore
//
//  An extension's CSS as WebKit user style sheets (`PageStyleSheet`): in no element of the page,
//  in neither `document.styleSheets` nor `adoptedStyleSheets`, so the page can neither read the
//  rules (and learn which extensions are installed) nor drop them, as in Safari and Chrome
//  (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md compares the ways).
//
//  - `insertCSS` and `removeCSS`: a sheet bound to the tab's web view (`forWKWebView:`), which
//    WebKit puts into the documents open there at the call and into no later one, as Chrome keeps
//    inserted CSS for one document. It goes into the top frame or into every frame; WebKit has no
//    way to reach one subframe (`styleTarget`). `InsertedStyleSheets` keeps a tab's sheets, so
//    `removeCSS` takes out the one an `insertCSS` added and nothing else.
//  - A content script's `css`: a sheet with WebKit's match patterns for the entry's `matches`
//    and `exclude_matches` (`patterns`), which WebKit checks against each document's own address.
//    WebKit matches the path alone and Chrome the path and query, so where the two would differ the
//    top frame gets the sheet when its document commits instead, decided by the entry's own matcher
//    (`StylePatterns.atCommit`).
//

import Foundation

/// Where a content script entry's CSS goes.
public enum StylePatterns: Equatable, Sendable {
    /// WebKit's patterns: every document they match is one the entry's patterns match too.
    case exact(include: [String], exclude: [String])
    /// Not on a web page: every pattern names another scheme, or none is valid.
    case nowhere
    /// WebKit's patterns cannot say what the entry says (globs, a port, a query, a path that does
    /// not end in `*`, or an exclusion with a `*` before its end): the top frame gets the CSS when
    /// its document commits, if the entry's matcher takes the address. Other frames do not.
    case atCommit
}

public enum ExtensionStyleSheets {
    /// WebKit's patterns for an entry's `matches`, `exclude_matches` and globs.
    public static func patterns(
        matches: [String], excludeMatches: [String], includeGlobs: [String] = [], excludeGlobs: [String] = []
    ) -> StylePatterns {
        var inexact = !includeGlobs.isEmpty || !excludeGlobs.isEmpty
        var include: [String] = []
        var exclude: [String] = []
        for (list, exclusion) in [(matches, false), (excludeMatches, true)] {
            for pattern in list {
                switch translate(pattern, exclusion: exclusion) {
                case .pattern(let webKit):
                    if exclusion {
                        if !exclude.contains(webKit) { exclude.append(webKit) }
                    } else if !include.contains(webKit) {
                        include.append(webKit)
                    }
                case .nowhere: break
                case .inexact: inexact = true
                }
            }
        }
        if inexact { return .atCommit }
        return include.isEmpty ? .nowhere : .exact(include: include, exclude: exclude)
    }

    enum Translated: Equatable {
        case pattern(String)
        case nowhere
        case inexact
    }

    /// One Chrome match pattern as WebKit's (`UserContentURLPattern`), measured in the tvOS 27.2
    /// simulator on 2026-11-21: WebKit refuses `<all_urls>` and a port (the pattern then matches
    /// nothing), and matches the path without the query (`/top` took `/top?skip=1`, and an
    /// exclusion `/top?skip=1*` excluded nothing). So an included pattern must end in `*` (its
    /// path then matches whatever query follows), and an excluded one may have a `*` only at its
    /// end and no `?` (WebKit then excludes at least what Chrome excludes).
    static func translate(_ pattern: String, exclusion: Bool) -> Translated {
        if pattern == "<all_urls>" { return .pattern("*://*/*") }
        guard let separator = pattern.range(of: "://") else { return .nowhere }
        let scheme = pattern[..<separator.lowerBound].lowercased()
        // Extensions' CSS reaches web pages only; `*` is http and https in both.
        guard ["*", "http", "https"].contains(scheme) else { return .nowhere }
        let rest = pattern[separator.upperBound...]
        guard let slash = rest.firstIndex(of: "/") else { return .nowhere }
        var host = rest[..<slash].lowercased()
        let path = String(rest[slash...])
        guard !host.contains("[") else { return .inexact }
        if let colon = host.lastIndex(of: ":") {
            let port = host[host.index(after: colon)...]
            if port.isEmpty || !(port == "*" || port.allSatisfy(\.isNumber)) { return .nowhere }
            // A port of `*` is any port, as WebKit's patterns are; a number is one WebKit cannot name.
            guard port == "*" else { return .inexact }
            host = String(host[..<colon])
        }
        let named = host.hasPrefix("*.") ? host.dropFirst(2) : host[...]
        guard !host.isEmpty, host == "*" || (!named.isEmpty && !named.contains("*")) else { return .nowhere }
        let stars = path.filter { $0 == "*" }.count
        if exclusion {
            guard !path.contains("?"), stars == 0 || (stars == 1 && path.hasSuffix("*")) else { return .inexact }
        } else {
            guard !path.contains("?"), path.hasSuffix("*") else { return .inexact }
        }
        return .pattern("\(scheme)://\(host)\(path)")
    }

    /// The sheets of a content script entry whose patterns WebKit can hold, one per CSS file
    /// (`css` gives a file's text, nil when the extension lacks it). Author level, as Chrome
    /// injects a content script's CSS.
    public static func contentSheets(_ entry: ExtensionManifest.ContentScript, css: (String) -> String?)
        -> [PageStyleSheet]
    {
        guard case .exact(let include, let exclude) = entry.stylePatterns else { return [] }
        return entry.css.compactMap(css).map {
            PageStyleSheet(
                source: $0, level: .author, patterns: include, excludePatterns: exclude,
                mainFrameOnly: !entry.allFrames)
        }
    }

    /// The CSS files of `entries` the top frame of a document at `url` gets when it commits: those
    /// of entries WebKit's patterns cannot hold, where the entry's own matcher takes `url`.
    public static func commitFiles(_ entries: [ExtensionManifest.ContentScript], url: URL) -> [String] {
        entries.filter { $0.stylePatterns == .atCommit && $0.matcher.matches(url) }.flatMap(\.css)
    }

    /// The address a sheet of extension `id` is known by in WebKit: one per sheet (`token`), as
    /// WebKit takes a sheet out of a document by its address. Under the extension's own files, so a
    /// relative `url()` in a file's CSS names a file of the extension, as in Safari.
    public static func baseURL(extensionID id: String, file: String?, token: Int) -> URL? {
        var components = URLComponents()
        components.scheme = ExtensionRuntime.scheme
        components.host = id
        components.path = "/" + (file ?? "")
        components.fragment = "wb-css-\(token)"
        return components.url
    }
}

/// The sheets extensions inserted (`insertCSS`) into the documents one tab shows now. A new
/// document drops them all, as Chrome's inserted CSS ends with its document.
public struct InsertedStyleSheets: Equatable, Sendable {
    public struct Sheet: Equatable, Sendable {
        public var extensionID: String
        /// What `removeCSS` must name to take it out, as Chrome's key: the CSS text or the files.
        public var key: String
        public var level: PageStyleSheet.Level
        public var allFrames: Bool
        /// Its number in this tab, for the WebKit object that holds it.
        public var token: Int
    }

    public private(set) var sheets: [Sheet] = []
    private var lastToken = 0

    /// The most one tab's documents hold: an extension inserting in a loop must not fill the TV's
    /// memory.
    public static let limit = 1000

    public init() {}

    /// `removeCSS`'s key for CSS given as text. Each file is a sheet of its own with its own key,
    /// and a file and text with the same CSS are different keys, as in Chrome.
    public static func key(css: String) -> String { "C:" + css }
    public static func key(file: String) -> String { "F:" + file }
    /// The key of a content script file that went in at its document's commit; no `removeCSS` names it.
    public static func contentKey(file: String) -> String { "M:" + file }

    /// Adds a sheet and answers its token, or nil when the tab holds `limit` already. The same CSS
    /// twice is two sheets, as in Chrome; one `removeCSS` takes out one of them.
    public mutating func insert(_ extensionID: String, key: String, level: PageStyleSheet.Level, allFrames: Bool)
        -> Int?
    {
        guard sheets.count < Self.limit else { return nil }
        lastToken += 1
        sheets.append(Sheet(extensionID: extensionID, key: key, level: level, allFrames: allFrames, token: lastToken))
        return lastToken
    }

    /// `removeCSS`: the latest sheet of `extensionID` with the same key, level and frames, as
    /// Chrome removes the last sheet inserted with that key and origin. Nil when there is none:
    /// another extension's sheet, or a sheet inserted into other frames, stays.
    public mutating func remove(_ extensionID: String, key: String, level: PageStyleSheet.Level, allFrames: Bool)
        -> Int?
    {
        guard
            let index = sheets.lastIndex(where: {
                $0.extensionID == extensionID && $0.key == key && $0.level == level && $0.allFrames == allFrames
            })
        else { return nil }
        return sheets.remove(at: index).token
    }

    /// Takes out every sheet `matching` says, and answers their tokens.
    public mutating func removeAll(where matching: (Sheet) -> Bool) -> [Int] {
        let gone = sheets.filter(matching).map(\.token)
        sheets.removeAll(where: matching)
        return gone
    }
}

extension ExtensionScripting {
    /// Where `insertCSS` or `removeCSS` puts its sheet.
    public struct StyleTarget: Equatable, Sendable {
        /// False: the top frame only.
        public var allFrames: Bool
        /// `allFrames` was asked for, but the extension does not reach every web page: a sheet in
        /// every frame would reach frames it may not (WebKit puts a web view's sheet into all of
        /// them, whatever their address), so it goes into the top frame only.
        public var narrowed: Bool

        public init(allFrames: Bool, narrowed: Bool = false) {
            self.allFrames = allFrames
            self.narrowed = narrowed
        }
    }

    /// The target of a CSS call in tab `tab`, whose frames the extension knows by document id
    /// (`frames`: document id to frame id). The top frame and every frame can be reached; a
    /// subframe alone cannot, and asking for one fails rather than styling frames that were not
    /// asked for.
    public static func styleTarget(
        _ injection: Injection, tab: Int, frames: [String: Int], reachesEveryPage: Bool
    ) -> Result<StyleTarget, Failure> {
        let verb = injection.action == .removeCSS ? "remove CSS from" : "insert CSS into"
        func subframe(_ what: String) -> Failure {
            Failure(
                "Cannot \(verb) \(what): this browser puts an extension's CSS only into a tab's top frame or all its frames."
            )
        }
        if injection.allFrames {
            return .success(StyleTarget(allFrames: reachesEveryPage, narrowed: !reachesEveryPage))
        }
        if let documentIds = injection.documentIds {
            for document in documentIds {
                guard let frame = frames[document] else {
                    return .failure(Failure("No document with id \(document) in tab \(tab)."))
                }
                guard frame == 0 else { return .failure(subframe("document \(document)")) }
            }
        } else if let frameIds = injection.frameIds {
            for frameId in frameIds where frameId != 0 {
                guard frames.values.contains(frameId) else {
                    return .failure(Failure("No frame with id \(frameId) in tab \(tab)."))
                }
                return .failure(subframe("frame \(frameId)"))
            }
        }
        return .success(StyleTarget(allFrames: false))
    }
}

extension ExtensionPermissions {
    /// Whether the hosts it holds cover every http and https page: `<all_urls>`, `*://*/*`, or
    /// both `http://*/*` and `https://*/*`.
    public static func reachesEveryPage(in manifest: ExtensionManifest, granted: Set<String>) -> Bool {
        let held = Set(hosts(in: manifest, granted: granted))
        return held.contains("<all_urls>") || held.contains("*://*/*")
            || (held.contains("http://*/*") && held.contains("https://*/*"))
    }
}
