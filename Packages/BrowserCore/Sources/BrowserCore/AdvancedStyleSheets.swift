//
//  AdvancedStyleSheets.swift
//  BrowserCore
//
//  The block lists' CSS rules (`#$#` rules with a body, as the engine picks them for each page) as
//  WebKit user style sheets (`PageStyleSheet`), in no element of the page: the page can neither
//  read them nor remove them (docs/bugs/2026-11-16-page-sees-advanced-css.md). They sit at the
//  author level, where they cascade as the style element they replace did, and where the rule
//  guard's inline `display: block !important` still shows a hidden element to measure it.
//
//  A web view keeps one sheet per host for the hosts of its last pages (`maximumHosts`), each
//  gated by WebKit to that host's documents, so a page of another host never gets it and the page
//  being left keeps its own while the next loads. The engine picks rules per page, so another page
//  of the same host can bring other rules (a `$path` rule, an exception for one address): until
//  the new document commits, the host's sheet holds both pages' rules, then the new page's alone.
//  Each rule must be one whole rule (`isWholeRule`) to join a sheet, so one that leaves a block, a
//  parenthesis, a string or a comment open cannot take the rules after it with it.
//

import Foundation

public struct AdvancedStyleSheets: Equatable, Sendable {
    /// Hosts whose sheets one web view keeps: the page shown, the one being left, a redirect's
    /// hops and the pages WebKit keeps for Back. A page that comes back after its host's sheet
    /// went gets it again at its navigation, before WebKit shows it.
    public static let maximumHosts = 8

    /// A page and the rules its host's sheet holds for it.
    struct Page: Equatable, Sendable {
        var url: URL
        var rules: [String]
    }

    struct Host: Equatable, Sendable {
        var name: String
        /// The page of this host shown now or last.
        var shown: Page?
        /// A main-frame navigation to this host that has not committed.
        var loading: Page?
    }

    /// The most recent first.
    private var hosts: [Host] = []

    public init() {}

    /// A main-frame navigation to `url` was allowed; `css` is what the engine gives it
    /// (`AdvancedRules.css`). Its host's sheet holds these rules, with those of the page of that
    /// host on screen until the navigation commits.
    public mutating func willLoad(_ url: URL, css: [String]) {
        guard let name = Self.host(of: url) else { return }
        let page = Page(url: url, rules: Self.sheetRules(css))
        var host = hosts.firstIndex { $0.name == name }.map { hosts.remove(at: $0) } ?? Host(name: name)
        host.loading = page
        hosts.insert(host, at: 0)
        if hosts.count > Self.maximumHosts { hosts.removeLast(hosts.count - Self.maximumHosts) }
    }

    /// The main frame committed `url`: its host's sheet holds the new page's rules alone. A load
    /// of any other host that did not commit (a redirect's hop, a download, one that failed or
    /// was replaced) goes.
    public mutating func didCommit(_ url: URL?) {
        let name = url.flatMap(Self.host(of:))
        for index in hosts.indices {
            if hosts[index].name == name, let loading = hosts[index].loading { hosts[index].shown = loading }
            hosts[index].loading = nil
        }
        hosts.removeAll { $0.shown == nil }
    }

    /// The rules changed (another engine, a rule the guard stopped, blocking turned off for a
    /// site): every kept page's rules again, from `css`.
    public mutating func refresh(_ css: (URL) -> [String]) {
        for index in hosts.indices {
            if let url = hosts[index].shown?.url { hosts[index].shown?.rules = Self.sheetRules(css(url)) }
            if let url = hosts[index].loading?.url { hosts[index].loading?.rules = Self.sheetRules(css(url)) }
        }
    }

    /// One sheet per host with rules.
    public var sheets: [PageStyleSheet] {
        hosts.compactMap { host in
            var rules = host.shown?.rules ?? []
            for rule in host.loading?.rules ?? [] where !rules.contains(rule) { rules.append(rule) }
            guard !rules.isEmpty else { return nil }
            return PageStyleSheet(
                source: rules.joined(separator: "\n"), level: .author,
                patterns: PageStyleSheet.patterns(forHost: host.name))
        }
    }

    /// The host a sheet for `url` is gated to: an http or https page's, as WebKit's match patterns
    /// can name it (`SiteStyleRules.isSite`). Nil for anything else (an IPv6 address, a file),
    /// which then gets no sheet.
    static func host(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(percentEncoded: true)?.lowercased(), SiteStyleRules.isSite(host)
        else { return nil }
        return host
    }

    /// The rules for a sheet from the engine's `css`: a bare selector hides what it matches
    /// (`AdvancedRulesScript.cssRules`), a rule that is not whole is left out, and each rule
    /// comes once, in the engine's order.
    public static func sheetRules(_ css: [String]) -> [String] {
        var seen: Set<String> = []
        return AdvancedRulesScript.cssRules(css).filter { isWholeRule($0) && seen.insert($0).inserted }
    }

    /// Whether `text` is one whole rule, as CSS reads it: everything it opens (a block, a
    /// parenthesis, a bracket, a string, a comment) it closes, its first top-level block ends it
    /// with only whitespace after, and nothing ends it early (a `;` at the top level, as after
    /// `@import`). Inside one style sheet anything left open would take the rules after it. A rule
    /// with a selector the browser does not know is still whole: the parser drops it alone.
    public static func isWholeRule(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        func at(_ index: Int) -> Unicode.Scalar? { index < scalars.count ? scalars[index] : nil }
        var open: [Unicode.Scalar] = []
        var ended = false
        var index = 0
        while let scalar = at(index) {
            if ended {
                // CSS whitespace only: a no-break space would start the next rule's selector.
                guard [" ", "\t", "\n", "\r", "\u{C}"].contains(scalar) else { return false }
                index += 1
                continue
            }
            switch scalar {
            case "\\":
                // An escape takes the next character, `\{` an escaped brace; at the end it has none.
                guard at(index + 1) != nil else { return false }
                index += 2
                continue
            case "\"", "'":
                // A string ends at its own quote; a newline in it, or the end, leaves it open.
                var end = index + 1
                while true {
                    guard let next = at(end), !["\n", "\r", "\u{C}"].contains(next) else { return false }
                    if next == "\\" {
                        end += 2
                        continue
                    }
                    if next == scalar { break }
                    end += 1
                }
                index = end + 1
                continue
            case "/" where at(index + 1) == "*":
                var end = index + 2
                while !(at(end) == "*" && at(end + 1) == "/") {
                    guard at(end) != nil else { return false }
                    end += 1
                }
                index = end + 2
                continue
            case "{": open.append("}")
            case "(": open.append(")")
            case "[": open.append("]")
            case "}", ")", "]":
                guard open.last == scalar else { return false }
                open.removeLast()
                ended = scalar == "}" && open.isEmpty
            case ";" where open.isEmpty:
                return false
            default:
                break
            }
            index += 1
        }
        return ended
    }
}
