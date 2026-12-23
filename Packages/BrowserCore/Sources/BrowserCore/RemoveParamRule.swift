//
//  RemoveParamRule.swift
//  BrowserCore
//
//  One `$removeparam` rule of a filter list (uBlock Origin's and AdGuard's option for taking a
//  parameter out of a request's address), read for page loads only: WebKit gives an app no way to
//  change any other request's address (docs/engine.md, Tracking parameters). The meaning is taken
//  from both projects' documentation; the code is ours.
//
//  Read as uBlock Origin reads a page load: `domain=` (`from=`) and `to=` both name the page being
//  opened, since a page is its own first party. So a `3p` rule never applies to one, and a rule
//  with only other request types (`xhr`, `script`) does not either. A rule with an option this
//  cannot honour is refused whole, never applied without the option.
//

import Foundation

public struct RemoveParamRule: Sendable {
    /// Why a line is not used.
    public enum Refusal: Error, Equatable, Sendable {
        /// Not a `$removeparam` rule at all.
        case notRemoveParam
        /// Applies only to requests a page makes, not to pages.
        case notForPages
        /// This option, or its value, cannot be honoured.
        case unsupported(String)
    }

    enum Value: Sendable {
        /// `$removeparam` with no value: every parameter.
        case all
        case name(String)
        /// Tried against `name=value`.
        case pattern(BoundedRegex)
    }

    var isException = false
    var isBadfilter = false
    var value: Value = .all
    /// `~`: every parameter but the ones `value` names.
    var isInverted = false
    /// The value as written, which an exception names to cancel the rule.
    var valueText = ""
    var address: AddressPattern
    var sites: [SiteCondition] = []
    /// What a `$badfilter` rule must agree on to cancel this one.
    var identity = ""

    /// The names of the option, `queryprune` being uBlock Origin's old one.
    static let names: Set<String> = ["removeparam", "queryprune"]

    public init(_ line: String) throws(Refusal) {
        guard line.utf8.count <= ConverterInput.maxLineBytes, !line.hasPrefix("!"),
            Self.names.contains(where: line.contains),
            let (body, options) = Self.split(line),
            options.contains(where: { Self.names.contains($0.name) })
        else { throw .notRemoveParam }
        isException = body.hasPrefix("@@")
        let pattern = String(isException ? body.dropFirst(2) : body)
        guard let address = AddressPattern(pattern) else {
            throw .unsupported("its address, a regular expression or too long")
        }
        self.address = address
        var forPages = false
        var otherTypes = false
        for option in options {
            switch option.name {
            case "removeparam", "queryprune":
                guard !option.isNegated else { throw .unsupported("~\(option.name)") }
                try read(value: option.value)
            case "badfilter" where !option.isNegated: isBadfilter = true
            case "doc", "document", "all":
                guard !option.isNegated else { throw .unsupported("~\(option.name)") }
                forPages = true
            case "domain", "from", "to":
                guard !option.isNegated, let site = SiteCondition(option.value) else {
                    throw .unsupported("\(option.name)=\(option.value)")
                }
                sites.append(site)
            // A page is its own first party.
            case "1p", "first-party", "strict1p", "strict-first-party":
                if option.isNegated { throw .notForPages }
            case "3p", "third-party", "strict3p", "strict-third-party":
                if !option.isNegated { throw .notForPages }
            case _ where Self.otherTypes.contains(option.name):
                // `~script` may or may not leave pages in: the documentation does not say.
                guard !option.isNegated else { throw .unsupported("~\(option.name)") }
                otherTypes = true
            default: throw .unsupported(option.name)
            }
        }
        if otherTypes, !forPages { throw .notForPages }
        identity =
            ([isException ? "@@" : "", pattern]
            + options.filter { $0.name != "badfilter" }.map(\.text).sorted()).joined(separator: "$")
    }

    /// Request types other than a page: the names uBlock Origin and AdGuard use.
    private static let otherTypes: Set<String> = [
        "css", "font", "frame", "image", "media", "object", "other", "ping", "script", "stylesheet", "subdocument",
        "websocket", "xhr", "xmlhttprequest",
    ]

    private mutating func read(value text: String) throws(Refusal) {
        valueText = text
        isInverted = text.hasPrefix("~")
        let wanted = isInverted ? String(text.dropFirst()) : text
        guard !wanted.isEmpty else {
            guard !isInverted else { throw .unsupported("removeparam=~") }
            return
        }
        guard wanted.hasPrefix("/"), let end = wanted.lastIndex(of: "/"), end > wanted.startIndex,
            ["", "i"].contains(wanted[wanted.index(after: end)...])
        else {
            value = .name(wanted)
            return
        }
        let source = wanted[wanted.index(after: wanted.startIndex)..<end].replacingOccurrences(of: "\\,", with: ",")
        guard let regex = BoundedRegex(source, ignoresCase: wanted.hasSuffix("i")) else {
            throw .unsupported("removeparam=\(text)")
        }
        value = .pattern(regex)
    }

    // MARK: Options

    struct Option {
        var text: String
        var name: String
        var value: String
        var isNegated: Bool
    }

    /// The rule's address part and its options. The options start at the first `$` after which
    /// everything reads as options, since a regular expression value has a `$` of its own.
    static func split(_ line: String) -> (body: Substring, options: [Option])? {
        for index in line.indices where line[index] == "$" {
            if let options = options(in: line[line.index(after: index)...]) { return (line[..<index], options) }
        }
        return nil
    }

    /// `text` split at its commas, one after a backslash belonging to a regular expression; nil when
    /// a part has no option's name.
    private static func options(in text: Substring) -> [Option]? {
        var parts: [String] = [""]
        var escaped = false
        for character in text {
            if character == ",", !escaped { parts.append("") } else { parts[parts.count - 1].append(character) }
            escaped = character == "\\" && !escaped
        }
        var result: [Option] = []
        for part in parts {
            let negated = part.hasPrefix("~")
            let pieces = part.dropFirst(negated ? 1 : 0).split(
                separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let name = pieces.first, !name.isEmpty,
                name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 })
            else { return nil }
            result.append(
                Option(
                    text: part, name: String(name), value: pieces.count > 1 ? String(pieces[1]) : "",
                    isNegated: negated))
        }
        return result
    }
}

/// The sites of a `domain=`, `from=` or `to=` option: hosts with everything below them, and
/// `amazon.*`, a name under any public suffix.
struct SiteCondition: Sendable {
    private var included: [String] = []
    private var excluded: [String] = []

    /// Nil for a value with a regular expression or nothing in it.
    init?(_ value: String) {
        for part in value.lowercased().split(separator: "|", omittingEmptySubsequences: false) {
            let host = part.hasPrefix("~") ? part.dropFirst() : part
            guard !host.isEmpty, host.allSatisfy({ $0.isLetter || $0.isNumber || ".-_*".contains($0) }),
                !host.dropLast(host.hasSuffix(".*") ? 2 : 0).contains("*")
            else { return nil }
            if part.hasPrefix("~") { excluded.append(String(host)) } else { included.append(String(host)) }
        }
    }

    func matches(host: String) -> Bool {
        !excluded.contains { Self.covers($0, host) }
            && (included.isEmpty || included.contains { Self.covers($0, host) })
    }

    private static func covers(_ site: String, _ host: String) -> Bool {
        guard site.hasSuffix(".*") else { return host == site || host.hasSuffix("." + site) }
        // `amazon.*`: the site's own name is `amazon`, whatever public suffix follows.
        let own = MediaRequest.site(of: host)
        let name = site.dropLast(2)
        guard let suffix = own.firstIndex(of: ".") else { return false }
        let stem = host.dropLast(own[suffix...].count)
        return stem == name || stem.hasSuffix("." + name)
    }
}
