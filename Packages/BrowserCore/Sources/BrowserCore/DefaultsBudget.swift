//
//  DefaultsBudget.swift
//  BrowserCore
//
//  UserDefaults is the one store tvOS promises to keep, and Apple staff put its budget near
//  500 KB. Bookmarks and settings are chosen by hand and stay small, but history and the tab
//  session grow with every page, and one URL can be kilobytes long. Each of those two gets a
//  share of the budget and is trimmed to it before it is written.
//

import Foundation

public enum DefaultsBudget {
    /// The whole budget for the app's defaults (Apple Developer Forums thread 16967).
    public static let total = 500 * 1024

    /// Visited pages, newest first. 400 typical entries take about 150 KB.
    public static let history = Share(maxItems: 400, maxBytes: 160 * 1024, maxItemBytes: 2 * 1024)
    /// Saved tabs, in tab order. The tab strip holds 24 at most.
    public static let session = Share(maxItems: 24, maxBytes: 48 * 1024, maxItemBytes: 4 * 1024)

    public struct Share: Sendable {
        /// Most items written.
        public let maxItems: Int
        /// Most bytes the items take as a JSON array.
        public let maxBytes: Int
        /// An item larger than this is left out: it would push out many ordinary ones.
        public let maxItemBytes: Int

        public init(maxItems: Int, maxBytes: Int, maxItemBytes: Int) {
            self.maxItems = maxItems
            self.maxBytes = maxBytes
            self.maxItemBytes = maxItemBytes
        }
    }

    /// The items to write: each one larger than `maxItemBytes` is left out, then the leading
    /// items are kept while they fit `maxItems` and `maxBytes`. Put the items to keep first.
    /// Sizes are those of `JSONEncoder`'s default output, which is how the app writes them.
    public static func trimmed<Item: Encodable>(_ items: [Item], to share: Share) -> [Item] {
        let encoder = JSONEncoder()
        var kept: [Item] = []
        var bytes = 2  // the array's brackets
        for item in items {
            guard kept.count < share.maxItems else { break }
            guard let size = try? encoder.encode(item).count, size <= share.maxItemBytes else { continue }
            let added = size + (kept.isEmpty ? 0 : 1)  // the comma before every item but the first
            guard bytes + added <= share.maxBytes else { break }
            kept.append(item)
            bytes += added
        }
        return kept
    }
}
