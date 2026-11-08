//
//  FilterListText.swift
//  BrowserCore
//
//  A filter list as published: Adblock Plus syntax with uBlock Origin's preprocessor
//  (`!#if env_firefox` … `!#else` … `!#endif`, `!#include filters-2026.txt`) and a header of
//  `! Key: value` comments. uBlock's own "filters.txt" is mostly includes, so a list read without
//  them loses most of its rules, and a list read without the conditions gets both sides of every
//  `!#if`. The build script and the app's refresh both go through here.
//

import Foundation

public enum FilterListText {

    /// The preprocessor tokens that are true here: WebKit, on a TV that asks for desktop pages,
    /// with no scriptlets, no HTML filtering and no IP address matching. Every other token is false.
    public static let environment: Set<String> = ["env_safari"]

    /// The most includes one list may pull in, and how deep they may nest.
    public static let maxIncludes = 32
    public static let maxIncludeDepth = 2

    public enum Line: Equatable, Sendable {
        case text(Substring)
        /// `!#include <name>`, in a branch that is on.
        case include(String)
    }

    /// The lines of `text` in branches that are on for `environment`, with the preprocessor lines
    /// themselves removed. An `!#include` becomes `.include`. An unclosed `!#if` runs to the end;
    /// a stray `!#else` or `!#endif` is dropped.
    public static func evaluate(_ text: String, environment: Set<String> = environment) -> [Line] {
        var stack: [(active: Bool, parentActive: Bool)] = []
        var active = true
        var lines: [Line] = []
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            guard line.hasPrefix("!#") else {
                if active { lines.append(.text(line)) }
                continue
            }
            let directive = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            if directive.hasPrefix("if ") || directive == "if" {
                let condition = evaluateCondition(String(directive.dropFirst(2)), environment: environment)
                stack.append((condition, active))
                active = active && condition
            } else if directive == "else" {
                guard let top = stack.popLast() else { continue }
                stack.append((!top.active, top.parentActive))
                active = top.parentActive && !top.active
            } else if directive == "endif" {
                guard let top = stack.popLast() else { continue }
                active = top.parentActive
            } else if directive.hasPrefix("include ") {
                if active {
                    lines.append(.include(directive.dropFirst("include ".count).trimmingCharacters(in: .whitespaces)))
                }
            }
        }
        return lines
    }

    /// `env_safari`, `!env_mobile`, `(env_chromium || env_edge) && !cap_html_filtering`. Unknown
    /// tokens are false; text that does not parse is false.
    public static func evaluateCondition(_ condition: String, environment: Set<String> = environment) -> Bool {
        var tokens: [String] = []
        var index = condition.startIndex
        while index < condition.endIndex {
            let character = condition[index]
            if character.isWhitespace {
                index = condition.index(after: index)
            } else if "()!".contains(character) {
                tokens.append(String(character))
                index = condition.index(after: index)
            } else if condition[index...].hasPrefix("&&") || condition[index...].hasPrefix("||") {
                tokens.append(String(condition[index...].prefix(2)))
                index = condition.index(index, offsetBy: 2)
            } else {
                var end = index
                while end < condition.endIndex,
                    condition[end].isLetter || condition[end].isNumber || condition[end] == "_"
                {
                    end = condition.index(after: end)
                }
                guard end > index else { return false }
                tokens.append(String(condition[index..<end]))
                index = end
            }
        }
        var position = 0
        func peek() -> String? { position < tokens.count ? tokens[position] : nil }
        func next() -> String? {
            defer { position += 1 }
            return peek()
        }
        func primary() -> Bool? {
            switch next() {
            case "!": return primary().map { !$0 }
            case "(":
                guard let value = orExpression(), next() == ")" else { return nil }
                return value
            case let token? where token.first?.isLetter == true || token.first == "_":
                return environment.contains(token)
            default: return nil
            }
        }
        func andExpression() -> Bool? {
            guard var value = primary() else { return nil }
            while peek() == "&&" {
                position += 1
                guard let right = primary() else { return nil }
                value = value && right
            }
            return value
        }
        func orExpression() -> Bool? {
            guard var value = andExpression() else { return nil }
            while peek() == "||" {
                position += 1
                guard let right = andExpression() else { return nil }
                value = value || right
            }
            return value
        }
        guard let value = orExpression(), position == tokens.count else { return false }
        return value
    }

    /// The address of `!#include name` in the list at `base`: a file in the same folder or one
    /// below it, on the same server, as uBlock Origin allows (Web Annoyances Ultralist is only
    /// `!#include filters/<name>.txt` lines). Nil for anything else: `..`, an absolute path or
    /// address, another host, an empty or `.` segment, or a `%` that could spell one.
    public static func includeURL(_ name: String, base: URL) -> URL? {
        let segments = name.split(separator: "/", omittingEmptySubsequences: false)
        guard !name.isEmpty, !name.contains("\\"), !name.contains(".."), !name.contains("?"), !name.contains("#"),
            !name.contains(":"), !name.contains("%"), !segments.contains(where: { $0.isEmpty || $0 == "." })
        else { return nil }
        let folder = base.deletingLastPathComponent()
        let url = folder.appendingPathComponent(name)
        guard url.host == base.host, url.scheme == base.scheme, url.path.hasPrefix(folder.path) else { return nil }
        return url
    }

    /// `text` with its conditions applied and its includes fetched in place. An include that
    /// fails, leaves the folder, or is past `maxIncludes` or `maxIncludeDepth` throws, so a list
    /// is used whole or not at all.
    public static func expand(
        _ text: String, base: URL, environment: Set<String> = environment,
        fetch: @Sendable (URL) async throws -> String
    ) async throws -> String {
        var count = 0
        func expand(_ text: String, base: URL, depth: Int) async throws -> [Substring] {
            var out: [Substring] = []
            for line in evaluate(text, environment: environment) {
                switch line {
                case .text(let text):
                    out.append(text)
                case .include(let name):
                    count += 1
                    guard depth < maxIncludeDepth, count <= maxIncludes, let url = includeURL(name, base: base) else {
                        throw IncludeError(name: name)
                    }
                    out.append(contentsOf: try await expand(try await fetch(url), base: url, depth: depth + 1))
                }
            }
            return out
        }
        return try await expand(text, base: base, depth: 0).joined(separator: "\n")
    }

    public struct IncludeError: Error, Equatable {
        public var name: String
    }

    /// The value of the header line `! <key>: value` in the first 60 lines, or nil.
    public static func header(_ key: String, in text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline).prefix(60) {
            guard line.hasPrefix("!") else { continue }
            let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
            guard body.lowercased().hasPrefix(key.lowercased() + ":") else { continue }
            return body.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// How often the list asks to be fetched again, from `! Expires: 4 days (update frequency)`,
    /// `! Expires: 12 hours` or `! Expires: 1 day`; nil when absent or unreadable. Kept between
    /// one hour and two weeks, so a typo neither hammers the server nor freezes the list.
    public static func expiry(in text: String) -> TimeInterval? {
        guard let value = header("Expires", in: text) else { return nil }
        let words = value.split(whereSeparator: { $0 == " " || $0 == "(" })
        guard let first = words.first, let amount = Double(first), amount > 0 else { return nil }
        let unit = words.dropFirst().first.map { $0.lowercased() } ?? "days"
        let seconds: Double
        if unit.hasPrefix("day") {
            seconds = amount * 86_400
        } else if unit.hasPrefix("hour") {
            seconds = amount * 3_600
        } else {
            return nil
        }
        return min(max(seconds, 3_600), 14 * 86_400)
    }

    /// The lines that are rules: not empty, not a `!` comment, not the `[Adblock Plus]` banner.
    public static func ruleCount(in text: String) -> Int {
        text.split(whereSeparator: \.isNewline).reduce(0) { count, line in
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            return trimmed.isEmpty || trimmed.hasPrefix("!") || trimmed.hasPrefix("[") ? count : count + 1
        }
    }
}
