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
        var text = spoken.trimmingCharacters(in: .whitespacesAndNewlines.union(trailingPunctuation))
        guard !text.isEmpty else { return nil }
        let joined = joiningSpokenDots(text)
        if joined != text, isAddress(joined, engine: engine) { text = joined }
        return URLResolver.url(from: hostLowered(text), engine: engine)
    }

    /// A host is case-insensitive, and Siri capitalises names ("YouTube.com"); a path is not, so
    /// only text without a slash or a space is lowered.
    private static func hostLowered(_ text: String) -> String {
        !text.contains("/") && !text.contains(" ") ? text.lowercased() : text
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
