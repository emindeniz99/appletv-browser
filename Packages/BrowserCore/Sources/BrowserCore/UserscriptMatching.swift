//
//  UserscriptMatching.swift
//  BrowserCore
//
//  Which pages a userscript or an extension's content script runs on. Two kinds of pattern:
//
//  - Chrome match patterns (`@match`, `@exclude-match`, a manifest's `matches`):
//    `<scheme>://<host><path>`, scheme `*` for http and https, host `*`, `*.example.com` (the
//    domain and its subdomains) or exact, an optional port (none means any), and a path where
//    `*` is anything, matched against the path and query.
//  - Greasemonkey globs (`@include`, `@exclude`): the whole address, `*` for anything, `.tld`
//    for a top-level domain, case-insensitive; or a regular expression written `/…/`.
//
//  Both become regular expressions whose text runs the same in NSRegularExpression (the main
//  frame, decided in Swift) and in JavaScript (each subframe decides for itself, since WebKit
//  injects user scripts into every frame or only the main one), so the two cannot disagree.
//

import Foundation

/// One pattern as a regular expression over an address without its fragment.
public struct URLMatchRule: Equatable, Hashable, Sendable, Codable {
    public var regex: String
    public var ignoresCase: Bool

    public init(regex: String, ignoresCase: Bool) {
        self.regex = regex
        self.ignoresCase = ignoresCase
    }

    /// The rule as a JavaScript `RegExp` expression.
    public var javaScript: String {
        "new RegExp(\(JavaScript.stringLiteral(regex)), \(ignoresCase ? "'i'" : "''"))"
    }
}

public enum MatchPattern {
    /// The schemes `<all_urls>` and an explicit scheme may name; `*` means http and https.
    static let schemes: Set<String> = ["http", "https", "file", "ftp", "ws", "wss"]

    /// The rule for a Chrome match pattern, or nil when the pattern is not valid.
    public static func rule(_ pattern: String) -> URLMatchRule? {
        if pattern == "<all_urls>" {
            return URLMatchRule(regex: "^(?:https?|wss?|ftp|file)://", ignoresCase: false)
        }
        guard let separator = pattern.range(of: "://") else { return nil }
        let scheme = pattern[..<separator.lowerBound].lowercased()
        let rest = pattern[separator.upperBound...]
        let schemeRegex: String
        if scheme == "*" {
            schemeRegex = "https?"
        } else if schemes.contains(scheme) {
            schemeRegex = scheme
        } else {
            return nil
        }
        guard let slash = rest.firstIndex(of: "/") else { return nil }
        let authority = rest[..<slash].lowercased()
        let path = String(rest[slash...])
        let pathRegex = path.map { $0 == "*" ? ".*" : escape($0) }.joined()
        if scheme == "file" {
            guard authority.isEmpty else { return nil }
            return URLMatchRule(regex: "^file://" + pathRegex + "$", ignoresCase: false)
        }
        guard let hostRegex = hostRegex(authority) else { return nil }
        return URLMatchRule(regex: "^" + schemeRegex + "://" + hostRegex + pathRegex + "$", ignoresCase: false)
    }

    /// `host[:port]` of a pattern as a regular expression, or nil when it is not valid.
    private static func hostRegex(_ authority: String) -> String? {
        var host = authority
        var portRegex = "(?::[0-9]+)?"
        if let colon = authority.lastIndex(of: ":"), !authority.hasSuffix("]") {
            let port = authority[authority.index(after: colon)...]
            host = String(authority[..<colon])
            if port == "*" {
                portRegex = "(?::[0-9]+)?"
            } else if !port.isEmpty, port.allSatisfy(\.isNumber) {
                portRegex = ":" + port
            } else {
                return nil
            }
        }
        guard !host.isEmpty else { return nil }
        if host == "*" { return "[^/?#:@]+" + portRegex }
        var exact = host
        var prefix = ""
        if host.hasPrefix("*.") {
            exact = String(host.dropFirst(2))
            prefix = "(?:[^/?#:@]+\\.)?"
        }
        guard !exact.isEmpty, !exact.contains("*") else { return nil }
        return prefix + exact.map(escape).joined() + portRegex
    }

    /// A character as itself in a regular expression: letters and digits stay, everything else
    /// is escaped, which both JavaScript and ICU read as the literal character.
    static func escape(_ character: Character) -> String {
        character.isASCII && (character.isLetter || character.isNumber) ? String(character) : "\\" + String(character)
    }
}

public enum IncludeGlob {
    /// A top-level domain for `.tld`: one label, or a two-letter country code behind a common
    /// second level (`co.uk`, `com.tr`).
    static let topLevelDomain = "\\.(?:[a-z0-9-]{2,63}|(?:com?|net|org|ac|gov|edu|ne|or|go|gob|nic)\\.[a-z]{2})"

    /// The rule for an `@include` or `@exclude` value, or nil for an empty one or a regular
    /// expression that does not compile.
    public static func rule(_ glob: String) -> URLMatchRule? {
        guard !glob.isEmpty else { return nil }
        if glob.count > 2, glob.hasPrefix("/"), let close = glob.lastIndex(of: "/"), close != glob.startIndex {
            let body = String(glob[glob.index(after: glob.startIndex)..<close])
            let flags = glob[glob.index(after: close)...]
            guard flags.allSatisfy({ "igmsuy".contains($0) }), !body.isEmpty,
                (try? NSRegularExpression(pattern: body)) != nil
            else { return nil }
            return URLMatchRule(regex: body, ignoresCase: flags.contains("i"))
        }
        var regex = "^"
        var index = glob.startIndex
        while index < glob.endIndex {
            let character = glob[index]
            if character == "*" {
                regex += ".*"
            } else if character == ".", glob[index...].lowercased().hasPrefix(".tld"),
                glob.index(index, offsetBy: 4) == glob.endIndex
                    || [":", "/", "?", "*"].contains(glob[glob.index(index, offsetBy: 4)])
            {
                regex += topLevelDomain
                index = glob.index(index, offsetBy: 4)
                continue
            } else {
                regex += MatchPattern.escape(character)
            }
            index = glob.index(after: index)
        }
        return URLMatchRule(regex: regex + "$", ignoresCase: true)
    }
}

/// Where one script runs: its patterns as rules, decided in Swift for the main frame and in
/// JavaScript for subframes.
public struct ScriptMatcher: Equatable, Sendable, Codable {
    /// Any of these lets the script in; empty means every page.
    public var includes: [URLMatchRule]
    /// Any of these keeps it out.
    public var excludes: [URLMatchRule]
    /// Patterns that were not valid, shown on the install sheet.
    public var invalid: [String]
    /// The script named patterns, but none was valid: it runs nowhere.
    public var matchesNothing: Bool

    public init(includes: [URLMatchRule], excludes: [URLMatchRule], invalid: [String], matchesNothing: Bool) {
        self.includes = includes
        self.excludes = excludes
        self.invalid = invalid
        self.matchesNothing = matchesNothing
    }

    /// A userscript's: `@match` and `@include` in, `@exclude` and `@exclude-match` out. With
    /// neither `@match` nor `@include` it runs on every page, as in Greasemonkey and Tampermonkey.
    public init(userscript metadata: UserscriptMetadata) {
        var invalid: [String] = []
        var includes: [URLMatchRule] = []
        for pattern in metadata.matches {
            if let rule = MatchPattern.rule(pattern) { includes.append(rule) } else { invalid.append(pattern) }
        }
        for glob in metadata.includes {
            if let rule = IncludeGlob.rule(glob) { includes.append(rule) } else { invalid.append(glob) }
        }
        var excludes: [URLMatchRule] = []
        for glob in metadata.excludes {
            if let rule = IncludeGlob.rule(glob) { excludes.append(rule) } else { invalid.append(glob) }
        }
        for pattern in metadata.excludeMatches {
            if let rule = MatchPattern.rule(pattern) { excludes.append(rule) } else { invalid.append(pattern) }
        }
        let named = !metadata.matches.isEmpty || !metadata.includes.isEmpty
        self.init(includes: includes, excludes: excludes, invalid: invalid, matchesNothing: named && includes.isEmpty)
    }

    /// An extension content script's: `matches` and `include_globs` in, `exclude_matches` and
    /// `exclude_globs` out. Chrome's globs are `*` and `?` only; they are read as Greasemonkey
    /// globs, the difference being `?`.
    public init(matches: [String], excludeMatches: [String], includeGlobs: [String], excludeGlobs: [String]) {
        var invalid: [String] = []
        var includes: [URLMatchRule] = []
        for pattern in matches {
            if let rule = MatchPattern.rule(pattern) { includes.append(rule) } else { invalid.append(pattern) }
        }
        var excludes: [URLMatchRule] = []
        for pattern in excludeMatches {
            if let rule = MatchPattern.rule(pattern) { excludes.append(rule) } else { invalid.append(pattern) }
        }
        for glob in excludeGlobs {
            if let rule = IncludeGlob.rule(glob) { excludes.append(rule) } else { invalid.append(glob) }
        }
        // Chrome: a page must match `matches`, and also one of `include_globs` when there are any.
        self.init(includes: includes, excludes: excludes, invalid: invalid, matchesNothing: includes.isEmpty)
        self.requiredGlobs = includeGlobs.compactMap(IncludeGlob.rule)
    }

    /// Chrome's `include_globs`: when present, one of them must match as well.
    public var requiredGlobs: [URLMatchRule] = []

    /// Whether the script runs on `url`.
    public func matches(_ url: URL) -> Bool {
        matches(address: Self.address(of: url))
    }

    /// Whether the script runs on `address` (an address without its fragment).
    public func matches(address: String) -> Bool {
        guard !matchesNothing else { return false }
        if !includes.isEmpty, !includes.contains(where: { Self.test($0, address) }) { return false }
        if !requiredGlobs.isEmpty, !requiredGlobs.contains(where: { Self.test($0, address) }) { return false }
        return !excludes.contains { Self.test($0, address) }
    }

    /// The address patterns are matched against: the whole URL without its fragment.
    public static func address(of url: URL) -> String {
        let text = url.absoluteString
        guard let hash = text.firstIndex(of: "#") else { return text }
        return String(text[..<hash])
    }

    static func test(_ rule: URLMatchRule, _ address: String) -> Bool {
        guard
            let regex = try? NSRegularExpression(
                pattern: rule.regex, options: rule.ignoresCase ? [.caseInsensitive] : [])
        else { return false }
        return regex.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)) != nil
    }

    /// A JavaScript function expression `function (href) { … }` that answers what `matches`
    /// answers, for a frame to decide for itself. It is strict, so a page that replaced `split`,
    /// `test` or `some` gets no `caller` past it: in sloppy mode the walk reached the userscript
    /// wrapper that called it, whose source holds the script's hook and secret
    /// (docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md).
    public var javaScriptTest: String {
        if matchesNothing { return "function () { return false; }" }
        func list(_ rules: [URLMatchRule]) -> String { "[" + rules.map(\.javaScript).joined(separator: ", ") + "]" }
        return """
            function (href) {
              'use strict';
              var a = String(href).split('#')[0];
              var hit = function (r) { try { return r.test(a); } catch (e) { return false; } };
              var inc = \(list(includes)), req = \(list(requiredGlobs)), exc = \(list(excludes));
              if (inc.length && !inc.some(hit)) { return false; }
              if (req.length && !req.some(hit)) { return false; }
              return !exc.some(hit);
            }
            """
    }
}
