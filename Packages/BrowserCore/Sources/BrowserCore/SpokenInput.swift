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
    /// in Turkish, "youtube nokta com", often with a full stop at the end. Anything that still
    /// is not an address becomes a search, as it would in the address bar. Nil when nothing was said.
    public static func address(_ spoken: String, engine: any WebSearch) -> URL? {
        var text = spoken.trimmingCharacters(in: .whitespacesAndNewlines.union(trailingPunctuation))
        guard !text.isEmpty else { return nil }
        text = text.replacingOccurrences(
            of: #"\s+(dot|nokta)\s+"#, with: ".", options: [.regularExpression, .caseInsensitive])
        // A host is case-insensitive, and Siri capitalises names ("YouTube.com"); a path is not, so
        // only text without a slash is lowered.
        if !text.contains("/") && !text.contains(" ") { text = text.lowercased() }
        return URLResolver.url(from: text, engine: engine)
    }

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

    private static let trailingPunctuation = CharacterSet(charactersIn: ".?!,")

    /// Letters and digits only, without case or accents ("İ" and "ı" fold to "i").
    private static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ı", with: "i")
        return String(plain.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}
