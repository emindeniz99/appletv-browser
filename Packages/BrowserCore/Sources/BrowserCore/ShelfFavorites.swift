//
//  ShelfFavorites.swift
//  BrowserCore
//
//  What the Apple TV Top Shelf shows: Continue Watching above the favourites (owner, 2026-11-12).
//  The app writes both, with a rendered tile image for each, into the App Group it shares with
//  its Top Shelf extension; the extension reads them (`ShelfSection`). The group is
//  `group.<app bundle id>`, which both targets' Info.plist carry as `WBAppGroup`, so no name is
//  written in code (README.md, Names).
//

import Foundation

public struct ShelfFavorites: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var title: String
        public var url: URL
        /// File name of the tile image in the store's folder.
        public var image: String?

        public init(title: String, url: URL, image: String? = nil) {
            self.title = title
            self.url = url
            self.image = image
        }
    }

    public var items: [Item]

    public init(items: [Item]) { self.items = items }

    /// Whether the active profile's favourites may reach the Top Shelf (owner, 2026-11-12): not
    /// Guest's, and never a profile's with a PIN, since the PIN is there to keep children out and
    /// the shelf shows on the Home Screen to anyone. When this is false the shelf is cleared,
    /// not left showing what another profile published.
    public static func mayShow(isGuest: Bool, hasPIN: Bool) -> Bool { !isGuest && !hasPIN }
}

/// The Top Shelf's Continue Watching: the start page's row (`WatchEntry`, normal tabs only), under
/// the same rule as the favourites (`ShelfFavorites.mayShow`).
public struct ShelfWatching: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        /// The page's title, or its site when the page had none.
        public var title: String
        /// The page the video plays on; selecting the item opens it.
        public var url: URL
        /// How much was watched, from 0 to 1 in whole percent; nil when the length is unknown.
        public var progress: Double?
        /// File name of the tile image in the store's folder.
        public var image: String?

        public init(title: String, url: URL, progress: Double?, image: String? = nil) {
            self.title = title
            self.url = url
            self.progress = progress
            self.image = image
        }
    }

    public var items: [Item]

    public init(items: [Item]) { self.items = items }

    /// The most videos the shelf shows, as the start page's row.
    public static let maxItems = 10

    /// The shelf's items for Continue Watching's entries, in their order (newest first), at most
    /// `maxItems`. Progress is rounded to a whole percent, so the player's saves every 10 s change
    /// the shelf (and wake its extension) about once per percent rather than on every save.
    public static func items(from entries: [WatchEntry]) -> [Item] {
        entries.prefix(maxItems).map { entry in
            let progress = entry.duration > 0 ? (entry.progress * 100).rounded() / 100 : nil
            let title = entry.title.isEmpty ? URLResolver.displayHost(entry.page) : entry.title
            return Item(title: title, url: entry.page, progress: progress)
        }
    }
}

/// One section of the Top Shelf as the extension builds it: Continue Watching first, then the
/// favourites, each only when it has an item.
public struct ShelfSection: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case continueWatching, favorites
    }

    public struct Item: Equatable, Sendable {
        /// Unique on the whole shelf.
        public var identifier: String
        public var title: String
        /// The tile image's file name in the store's folder.
        public var image: String?
        /// Opens the page in the app (`ShelfLink`).
        public var link: URL?
        /// For `playbackProgress`; nil shows no bar.
        public var progress: Double?
    }

    public var kind: Kind
    public var items: [Item]

    public static func sections(favorites: ShelfFavorites?, watching: ShelfWatching?) -> [ShelfSection] {
        let watched = (watching?.items ?? []).enumerated().map { index, item in
            Item(
                identifier: "watch-\(index)-\(item.url.absoluteString)", title: item.title, image: item.image,
                link: ShelfLink.openLink(for: item.url), progress: item.progress)
        }
        let favorite = (favorites?.items ?? []).enumerated().map { index, item in
            Item(
                identifier: "\(index)-\(item.url.absoluteString)", title: item.title, image: item.image,
                link: ShelfLink.openLink(for: item.url), progress: nil)
        }
        return [ShelfSection(kind: .continueWatching, items: watched), ShelfSection(kind: .favorites, items: favorite)]
            .filter { !$0.items.isEmpty }
    }
}

/// The App Group named in a bundle's Info.plist (`WBAppGroup = group.$(APP_BUNDLE_ID)`).
public enum AppGroup {
    public static let infoKey = "WBAppGroup"

    public static func identifier(in bundle: Bundle = .main) -> String? {
        guard let value = bundle.object(forInfoDictionaryKey: infoKey) as? String, !value.isEmpty else { return nil }
        return value
    }
}

/// Where the shelf is kept: a key in the group's suite and the tile images in a folder of the
/// group's container.
public struct ShelfStore {
    public let defaults: UserDefaults
    public let folder: URL

    static let key = "shelf.favorites"
    static let watchingKey = "shelf.watching"

    public init(defaults: UserDefaults, folder: URL) {
        self.defaults = defaults
        self.folder = folder
    }

    /// The App Group's store, nil when the bundle names no group or the system gives no container
    /// for it (a build signed without the group).
    public static func group(in bundle: Bundle = .main) -> ShelfStore? {
        guard let id = AppGroup.identifier(in: bundle),
            let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id),
            let defaults = UserDefaults(suiteName: id)
        else { return nil }
        return ShelfStore(defaults: defaults, folder: container.appending(path: "Shelf", directoryHint: .isDirectory))
    }

    public func load() -> ShelfFavorites? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(ShelfFavorites.self, from: data)
    }

    public func save(_ favorites: ShelfFavorites) {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        defaults.set(data, forKey: Self.key)
    }

    public func loadWatching() -> ShelfWatching? {
        guard let data = defaults.data(forKey: Self.watchingKey) else { return nil }
        return try? JSONDecoder().decode(ShelfWatching.self, from: data)
    }

    public func save(_ watching: ShelfWatching) {
        guard let data = try? JSONEncoder().encode(watching) else { return }
        defaults.set(data, forKey: Self.watchingKey)
    }

    /// What the extension shows, from what the app last saved.
    public func sections() -> [ShelfSection] {
        ShelfSection.sections(favorites: load(), watching: loadWatching())
    }

    /// Removes both lists and every tile image, so the shelf shows its empty state.
    public func clear() {
        defaults.removeObject(forKey: Self.key)
        defaults.removeObject(forKey: Self.watchingKey)
        try? FileManager.default.removeItem(at: folder)
    }
}
