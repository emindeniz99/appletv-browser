//
//  UserscriptMetadata.swift
//  BrowserCore
//
//  The `// ==UserScript==` block at the top of a userscript, read as Greasemonkey and
//  Tampermonkey read it: one `// @key value` per line, keys repeat for lists (`@match`,
//  `@grant`), and `@name:tr`-style localised keys sit beside the plain ones. What the browser
//  does with each key is in docs/engine.md (Userscripts).
//

import Foundation

public struct UserscriptMetadata: Equatable, Sendable, Codable {
    /// When the script runs in a document (`@run-at`).
    public enum RunAt: String, Equatable, Sendable, Codable {
        /// Before the page's own scripts: `WKUserScriptInjectionTimeAtDocumentStart`.
        case documentStart = "document-start"
        /// Once the document is parsed, before its subresources finish: DOMContentLoaded.
        case documentEnd = "document-end"
        /// After DOMContentLoaded, when the page is idle; Greasemonkey's and Tampermonkey's default.
        case documentIdle = "document-idle"
        /// As soon as `document.body` exists (Violentmonkey and Tampermonkey).
        case documentBody = "document-body"
    }

    /// Which world the script asks for (`@inject-into`, Violentmonkey's key).
    public enum InjectInto: String, Equatable, Sendable, Codable {
        /// The browser chooses: the page's world unless a grant must stay out of the page's reach
        /// (`UserscriptRuntime.runsInPageWorld`).
        case auto
        /// The page's own world, as long as every grant is one the page may reach; else, as for
        /// `auto`, a world of its own (`UserscriptRuntime.runsInPageWorld`).
        case page
        /// A world of its own, apart from the page's scripts, even with `@grant none`.
        case content
    }

    public var name: String
    /// `@name:<locale>`, by locale ("tr", "pt-BR").
    public var localizedNames: [String: String] = [:]
    public var namespace: String = ""
    public var version: String = ""
    public var description: String = ""
    public var author: String = ""
    public var matches: [String] = []
    public var includes: [String] = []
    public var excludes: [String] = []
    /// `@exclude-match`: Chrome match patterns that keep the script out.
    public var excludeMatches: [String] = []
    public var runAt: RunAt = .documentIdle
    /// The `@run-at` value when it was one the browser does not support (`context-menu`); the
    /// script then never runs on its own.
    public var unsupportedRunAt: String?
    /// `@grant` values as written. An empty list is Greasemonkey 4's "none".
    public var grants: [String] = []
    /// `@require` addresses, fetched and pinned at install.
    public var requires: [String] = []
    /// `@resource name url` pairs; the browser does not fetch them (docs/engine.md).
    public var resources: [String: String] = [:]
    /// `@connect` hosts that `GM_xmlhttpRequest` may reach.
    public var connects: [String] = []
    public var noframes = false
    /// `@inject-into`; `auto` when missing or not one of the three.
    public var injectInto: InjectInto = .auto
    /// `@unwrap`: the code runs as written, at the top level of the page's world, without the GM API.
    public var unwrap = false
    public var updateURL: String?
    public var downloadURL: String?
    public var homepageURL: String?

    public init(name: String) {
        self.name = name
    }

    /// Why a script could not be read.
    public enum ParseError: Error, Equatable, Sendable {
        /// No `// ==UserScript==` … `// ==/UserScript==` block.
        case noMetadataBlock
        /// The block has no `@name`.
        case noName
    }

    /// The metadata block of `source`, its text included, or an error. Only the first block
    /// counts; lines inside it that are not `// @key value` are skipped, as Tampermonkey does.
    public static func parse(_ source: String) -> Result<UserscriptMetadata, ParseError> {
        guard let block = block(in: source) else { return .failure(.noMetadataBlock) }
        var name: String?
        var metadata = UserscriptMetadata(name: "")
        for rawLine in block.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("//") else { continue }
            line = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("@") else { continue }
            let parts = line.dropFirst().split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard let rawKey = parts.first else { continue }
            let key = String(rawKey)
            let value = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
            if key.hasPrefix("name:") {
                metadata.localizedNames[String(key.dropFirst(5))] = value
                continue
            }
            switch key {
            case "name": name = name ?? value
            case "namespace": metadata.namespace = value
            case "version": metadata.version = value
            case "description": if metadata.description.isEmpty { metadata.description = value }
            case "author": metadata.author = value
            case "match": if !value.isEmpty { metadata.matches.append(value) }
            case "include": if !value.isEmpty { metadata.includes.append(value) }
            case "exclude": if !value.isEmpty { metadata.excludes.append(value) }
            case "exclude-match": if !value.isEmpty { metadata.excludeMatches.append(value) }
            case "grant": if !value.isEmpty { metadata.grants.append(value) }
            case "require": if !value.isEmpty { metadata.requires.append(value) }
            case "connect": if !value.isEmpty { metadata.connects.append(value.lowercased()) }
            case "noframes": metadata.noframes = true
            case "unwrap": metadata.unwrap = true
            case "inject-into": metadata.injectInto = InjectInto(rawValue: value.lowercased()) ?? .auto
            case "updateURL": metadata.updateURL = value.isEmpty ? nil : value
            case "downloadURL", "installURL": metadata.downloadURL = value.isEmpty ? nil : value
            case "homepageURL", "homepage", "website": metadata.homepageURL = value.isEmpty ? nil : value
            case "resource":
                let pair = value.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
                if pair.count == 2 {
                    metadata.resources[String(pair[0])] = String(pair[1]).trimmingCharacters(in: .whitespaces)
                }
            case "run-at":
                switch value {
                case "document-start": metadata.runAt = .documentStart
                case "document-end": metadata.runAt = .documentEnd
                case "document-body": metadata.runAt = .documentBody
                case "document-idle", "": metadata.runAt = .documentIdle
                default: metadata.unsupportedRunAt = value
                }
            default: break
            }
        }
        guard let name, !name.isEmpty else { return .failure(.noName) }
        metadata.name = name
        return .success(metadata)
    }

    /// The text between `// ==UserScript==` and `// ==/UserScript==`, or nil.
    public static func block(in source: String) -> Substring? {
        guard let start = source.range(of: "==UserScript=="),
            let end = source.range(of: "==/UserScript==", range: start.upperBound..<source.endIndex)
        else { return nil }
        return source[start.upperBound..<end.lowerBound]
    }

    /// The name to show for `languages` (most preferred first): `@name:<language>` for the first
    /// language when the script has one, else `@name`. Only the first counts: `@name` is usually
    /// in English, so an English user must not get a second language's name.
    public func displayName(languages: [String]) -> String {
        for language in languages.prefix(1) {
            if let name = localizedNames[language] { return name }
            if let base = language.split(separator: "-").first, let name = localizedNames[String(base)] {
                return name
            }
        }
        return name
    }

    // MARK: Grants

    /// The script asked for no API at all (`@grant none`, or no `@grant`, Greasemonkey 4's
    /// default): it runs in the page's own world, as a page script would.
    public var grantsNone: Bool {
        grants.isEmpty || grants.allSatisfy { $0 == "none" }
    }

    /// The script reaches the page's own JavaScript through `unsafeWindow`.
    public var grantsUnsafeWindow: Bool { grants.contains("unsafeWindow") }

    /// Whether the script asked for `window.onurlchange` (Tampermonkey's `urlchange` event).
    public var grantsURLChange: Bool { grants.contains("window.onurlchange") }

    /// The `GM_*` and `GM.*` functions granted, by their underscore name (`GM.getValue` counts
    /// as `GM_getValue`, `GM.xmlHttpRequest` as `GM_xmlhttpRequest`), sorted.
    public var grantedFunctions: [String] {
        Array(Set(grants.compactMap(Self.functionName))).sorted()
    }

    /// The underscore name of a `GM_*` or `GM.*` grant, nil for other grants. The promise forms
    /// whose case differs map to the underscore spelling (`GM.getResourceUrl` is
    /// `GM_getResourceURL`), and `GM_cookie.list`-style grants to `GM_cookie`.
    public static func functionName(_ grant: String) -> String? {
        let member: String
        if grant.hasPrefix("GM_") {
            member = String(grant.dropFirst(3))
        } else if grant.hasPrefix("GM.") {
            member = String(grant.dropFirst(3))
        } else {
            return nil
        }
        if member.hasPrefix("cookie") { return "GM_cookie" }
        switch member {
        case "xmlHttpRequest", "xmlhttpRequest": return "GM_xmlhttpRequest"
        case "getResourceUrl", "getResourceURL": return "GM_getResourceURL"
        default: return "GM_" + member
        }
    }

    /// The granted functions this browser does not provide; they throw a clear error when called.
    public var unsupportedGrants: [String] {
        grantedFunctions.filter { !UserscriptRuntime.supportedFunctions.contains($0) }
    }
}

// MARK: - Versions

/// Compares userscript versions the way Greasemonkey and Firefox's toolkit do, simplified:
/// dot-separated parts, each a number followed by an optional suffix; numbers compare as numbers,
/// a missing part is 0, and a part with a suffix ("1b") sorts before the same number without one.
public enum UserscriptVersion {
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        compare(candidate, installed) == .orderedDescending
    }

    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = lhs.split(separator: ".").map(part)
        let right = rhs.split(separator: ".").map(part)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : (0, "")
            let b = index < right.count ? right[index] : (0, "")
            if a.0 != b.0 { return a.0 < b.0 ? .orderedAscending : .orderedDescending }
            if a.1 != b.1 {
                // No suffix is the release, newer than any suffix ("1" > "1b").
                if a.1.isEmpty { return .orderedDescending }
                if b.1.isEmpty { return .orderedAscending }
                return a.1 < b.1 ? .orderedAscending : .orderedDescending
            }
        }
        return .orderedSame
    }

    private static func part(_ text: Substring) -> (Int, String) {
        let digits = text.prefix(while: \.isNumber)
        return (Int(digits) ?? 0, String(text.dropFirst(digits.count)))
    }
}
