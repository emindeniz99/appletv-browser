//
//  SpokenInput.swift
//  BrowserCore
//
//  What Siri hands the app (an address, a search, a favourite's name), turned into what the
//  browser opens. The App Intents in the app call these and then the same open path as a deep link.
//

import Foundation

public enum SpokenInput {
    /// Where a spoken address goes. Siri writes an address as "youtube.com", "YouTube dot com" or,
    /// in another language, with that language's word for the dot ("youtube nokta com", "youtube
    /// Punkt de", "youtubeドットcom"; `PageWords.spokenDot`, every language, since Siri's language
    /// is not the app's), often with a full stop at the end. The words become dots only when the
    /// result is an address, so "le point de vente" stays as said. Anything that is not an address
    /// becomes a search, as it would in the address bar. Nil when nothing was said.
    public static func address(_ spoken: String, engine: any WebSearch) -> URL? {
        let text = spoken.trimmingCharacters(in: .whitespacesAndNewlines.union(trailingPunctuation))
        guard !text.isEmpty else { return nil }
        let address = typedAddress(text, dictated: true, engine: engine) ?? hostLowered(text)
        return URLResolver.url(from: address, engine: engine)
    }

    /// The address that text in the address field means when dictation left it in spoken form, or
    /// nil to take the text as it is (C8). Dictation, on the TV's keyboard or the phone's, writes an
    /// address as it heard it: "example dot com", "w w w example dot com", "Hacker news.com",
    /// "Example.com." These become "example.com", "www.example.com", "hackernews.com".
    ///
    /// The field is also where people type searches, so a search must never turn into an address:
    ///
    /// - The result must be an address (`URLResolver`), or nothing changes.
    /// - Without `dictated`, the text must read as spoken: a spoken dot that joins an address
    ///   (`PageWords.spokenDot`, every language, as for Siri), a spelled-out "w w w", Voice Control's
    ///   tokens ("w\letter", "\dot"), or a full stop after an address. Capitals alone are left as
    ///   typed: a host does not care.
    /// - Words run together into a host only before its first dot, at most three of them ("new york
    ///   times dot com"), and only when nothing after that dot has a space, so "le point de vente"
    ///   and "Mr. Smith" stay words. Four words or more read as a sentence.
    public static func typedAddress(_ text: String, dictated: Bool, engine: any WebSearch) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var out = trimmed
        var spoken = false
        // Voice Control's tokens, which nobody types: the dots they leave may have spaces around them.
        let untokened = withoutVoiceControlTokens(out)
        if untokened != out {
            spoken = true
            out = untokened.replacingOccurrences(of: #"\s*\.\s*"#, with: ".", options: .regularExpression)
        }
        // Dots first, so "www dot example" keeps one dot after "www".
        let joined = joiningSpokenDots(out)
        if joined != out {
            spoken = true
            out = joined
        }
        let www =
            spelledWWW?.stringByReplacingMatches(
                in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "www.") ?? out
        if www != out {
            spoken = true
            out = www
        }
        let unpunctuated = out.trimmingCharacters(in: .whitespacesAndNewlines.union(trailingPunctuation))
        if unpunctuated != out, isAddress(unpunctuated, engine: engine) { spoken = true }
        out = unpunctuated
        if dictated || spoken { out = wordsJoinedIntoHost(out) }
        out = hostLowered(out)
        guard dictated || spoken, out != trimmed, isAddress(out, engine: engine) else { return nil }
        return out
    }

    /// Whether a change to the address field reads as dictation rather than keys. A key, on the TV's
    /// keyboard or the phone's (whose autocorrection the field turns off), adds or deletes one
    /// character per change; dictation puts in a phrase at once, or replaces one as it hears more.
    /// So a change that puts in two characters or more counts. The search screen keeps the answer
    /// until the field is empty again, so fixing one letter after dictating keeps the clean-up.
    /// What the TV's dictation really sends is a device check (C8).
    public static func isDictatedChange(from old: String, to new: String) -> Bool {
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let oldRest = old.dropFirst(prefix)
        let newRest = new.dropFirst(prefix)
        let suffix = zip(oldRest.reversed(), newRest.reversed()).prefix { $0 == $1 }.count
        return newRest.count - suffix >= 2
    }

    /// `text` without the Voice Control tokens tvOS dictation sometimes leaves in a field: "w\letter"
    /// is "w", "4\number" is "4", "\dot" (or ".\dot") is ".", and any other "\word" is the word. The
    /// token forms come from a fork of tvOSBrowser by tydebeer (`VoiceInputSanitizer`, commit
    /// 4b88b82, no licence; docs/SOURCES.md); the code is this file's own.
    static func withoutVoiceControlTokens(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var out = text
        for (pattern, template) in [
            (#"([\p{L}\p{N}])\\(?:letter|number)\b"#, "$1"), (#"\.?\\dot\b"#, "."), (#"\\([\p{L}]+)"#, "$1"),
        ] {
            out = out.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return out
    }

    /// "w w w" (or "W.W.W.") said at the start, followed by the rest of the address.
    private static let spelledWWW = try? NSRegularExpression(
        pattern: #"^w[\s.]*w[\s.]*w(?:\s*\.\s*|\s+)(?=\S)"#, options: .caseInsensitive)

    /// "Hacker news.com" as "Hackernews.com": the words before the first dot run together when there
    /// are at most three and nothing after the dot has a space.
    private static func wordsJoinedIntoHost(_ text: String) -> String {
        guard let dot = text.firstIndex(of: "."), text[..<dot].contains(where: \.isWhitespace) else { return text }
        let head = text[..<dot]
        let tail = text[dot...]
        guard !tail.contains(where: \.isWhitespace), !head.contains("/"),
            head.split(whereSeparator: \.isWhitespace).count <= 3
        else { return text }
        return head.filter { !$0.isWhitespace } + tail
    }

    /// A host is case-insensitive, and Siri and dictation capitalise names ("YouTube.com",
    /// "İnstagram.com" in Turkish); a path is not, so only text without a slash or a space is lowered.
    /// Turkish "İ" lowers to "i" plus a combining dot, another host, so it is written as "i" first.
    private static func hostLowered(_ text: String) -> String {
        !text.contains("/") && !text.contains(" ")
            ? text.replacingOccurrences(of: "İ", with: "i").lowercased() : text
    }

    private static func isAddress(_ text: String, engine: any WebSearch) -> Bool {
        let text = hostLowered(text)
        return !text.contains(where: \.isWhitespace)
            && URLResolver.url(from: text, engine: engine) != engine.searchURL(for: text)
    }

    /// `text` with each spoken dot written as ".". A word in a script that puts spaces between
    /// words ("dot", "Punkt") needs a space on each side; one that may touch its neighbours
    /// ("ドット", "点", the mark "。") needs a Latin letter or a digit on each side.
    static func joiningSpokenDots(_ text: String) -> String {
        var out = text
        for expression in spokenDots {
            out = expression.stringByReplacingMatches(
                in: out, range: NSRange(out.startIndex..., in: out), withTemplate: ".")
        }
        return out
    }

    private static let spokenDots: [NSRegularExpression] = {
        let words = PageWords.union(\.spokenDot).map(NSRegularExpression.escapedPattern(for:))
        let spaced = words.filter { $0.range(of: #"^[\p{Latin}\p{Cyrillic}]+$"#, options: .regularExpression) != nil }
        let touching = words.filter { !spaced.contains($0) }
        var patterns: [String] = []
        if !spaced.isEmpty { patterns.append(#"\s+(?:"# + spaced.joined(separator: "|") + #")\s+"#) }
        if !touching.isEmpty {
            patterns.append(#"(?<=[A-Za-z0-9])\s*(?:"# + touching.joined(separator: "|") + #")\s*(?=[A-Za-z0-9])"#)
        }
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()

    /// The search page for spoken search text, or nil when nothing was said.
    public static func search(_ spoken: String, engine: any WebSearch) -> URL? {
        let text = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return engine.searchURL(for: text)
    }

    /// The favourites a spoken name can mean, best first: a title said exactly, then one that
    /// starts with it, then one that contains it, by title or by site ("hacker news",
    /// "ycombinator"). Case, accents, spaces and punctuation are ignored, so "Hackernews" and
    /// "hacker news." find "Hacker News". An empty name matches nothing.
    public static func favorites<Item>(
        named spoken: String, in items: [Item], title: (Item) -> String, url: (Item) -> URL
    ) -> [Item] {
        let query = folded(spoken)
        guard !query.isEmpty else { return [] }
        var ranked: [(rank: Int, index: Int)] = []
        for (index, item) in items.enumerated() {
            let name = folded(title(item))
            let host = folded(URLResolver.displayHost(url(item)))
            if name == query {
                ranked.append((0, index))
            } else if name.hasPrefix(query) || host.hasPrefix(query) {
                ranked.append((1, index))
            } else if name.contains(query) || host.contains(query) {
                ranked.append((2, index))
            }
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map { items[$0.index] }
    }

    /// What dictation may end a sentence with: Chinese and Japanese end it with "。".
    private static let trailingPunctuation = CharacterSet(charactersIn: ".?!,。")

    /// Letters and digits only, without case or accents ("İ" and "ı" fold to "i").
    private static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ı", with: "i")
        return String(plain.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}
