//
//  ShelfFavorites.swift
//  BrowserCore
//
//  The favourites shown on the Apple TV Top Shelf. The app writes them, with a rendered tile
//  image for each, into the App Group it shares with its Top Shelf extension; the extension
//  reads them. The group is `group.<app bundle id>`, which both targets' Info.plist carry as
//  `WBAppGroup`, so no name is written in code (README.md, Names).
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

    /// Removes the list and every tile image, so the shelf shows its empty state.
    public func clear() {
        defaults.removeObject(forKey: Self.key)
        try? FileManager.default.removeItem(at: folder)
    }
}
