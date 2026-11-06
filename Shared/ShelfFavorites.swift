//
//  ShelfFavorites.swift
//  Browser (app and Top Shelf extension)
//
//  The favourites shown on the Apple TV Top Shelf. The app writes them, with a rendered tile
//  image for each, into the shared app group; the extension reads them.
//

import Foundation

/// Nonisolated because the Top Shelf extension reads it outside the main actor.
nonisolated struct ShelfFavorites: Codable {
    nonisolated struct Item: Codable, Equatable {
        var title: String
        var url: URL
        /// File name of the tile image in `imageFolder`.
        var image: String?
    }

    var items: [Item]

    static let groupID = "group.local.appletvbrowser"
    private static let key = "shelf.favorites"

    static var imageFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent("Shelf", isDirectory: true)
    }

    static func load() -> ShelfFavorites? {
        guard let data = UserDefaults(suiteName: groupID)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ShelfFavorites.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.groupID)?.set(data, forKey: Self.key)
    }
}
