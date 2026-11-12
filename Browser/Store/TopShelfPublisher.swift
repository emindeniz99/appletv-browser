//
//  TopShelfPublisher.swift
//  Browser
//
//  Keeps the Top Shelf in step with Continue Watching and your favourites: renders a tile for each
//  into the App Group shared with the Top Shelf extension (`ShelfStore`) and tells tvOS the shelf
//  changed. Only the active profile's, and only when `ShelfFavorites.mayShow` allows it; otherwise
//  the shelf is cleared (`ProfileContext.updateTopShelf`). Continue Watching comes from the
//  profile's store, which keeps positions for normal tabs only, so a private tab's video never
//  reaches the shelf.
//

import BrowserCore
import BrowserStore
import Observation
import SwiftUI
import TVServices

@MainActor
final class TopShelfPublisher {
    static let shared = TopShelfPublisher()

    private var observation: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    /// The store whose position changes the shelf follows, to stop following it.
    private weak var watchedStore: BrowserStore?
    private let maxItems = 12
    /// The favourites to show; nil until they are first read, so nothing is published before.
    private var favorites: [ShelfFavorites.Item]?
    private var watching: [ShelfWatching.Item] = []

    /// Publishes the shelf a second after it starts, and again after every change to the
    /// favourites or to Continue Watching once they have been still for a second.
    func start(library: LibraryStore, store: BrowserStore) {
        stop()
        watchedStore = store
        watching = Self.watching(in: store)
        store.onPositionsChange = { [weak self, weak store] in
            guard let self, let store else { return }
            let items = Self.watching(in: store)
            guard items != watching else { return }
            watching = items
            publishSoon()
        }
        observation = Task { [weak self, maxItems] in
            let favorites = Observations {
                library.favorites.prefix(maxItems).map { ShelfFavorites.Item(title: $0.title, url: $0.url) }
            }
            for await items in favorites where items != self?.favorites {
                self?.favorites = items
                self?.publishSoon()
            }
        }
    }

    /// Guest, or a profile with a PIN: nothing of it reaches the Top Shelf, and what another
    /// profile published goes too, so the shelf shows tvOS's empty state.
    func clear() {
        stop()
        ShelfStore.group()?.clear()
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    private func stop() {
        observation?.cancel()
        observation = nil
        publishTask?.cancel()
        publishTask = nil
        watchedStore?.onPositionsChange = {}
        watchedStore = nil
        favorites = nil
        watching = []
    }

    private static func watching(in store: BrowserStore) -> [ShelfWatching.Item] {
        ShelfWatching.items(from: store.continueWatching(limit: ShelfWatching.maxItems))
    }

    private func publishSoon() {
        guard let favorites else { return }
        let watching = self.watching
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let store = ShelfStore.group() else { return }
            let folder = store.folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var shownFavorites: [ShelfFavorites.Item] = []
            for var item in favorites {
                item.image = await self?.tile(
                    named: Self.fileName(for: item.url.normalizedForComparison), url: item.url, in: folder)
                guard !Task.isCancelled else { return }
                shownFavorites.append(item)
            }
            // One tile per site: the app keeps no picture of a page by its address.
            var shownWatching: [ShelfWatching.Item] = []
            for var item in watching {
                let site = "site:" + URLResolver.displayHost(item.url)
                item.image = await self?.tile(named: Self.fileName(for: site), url: item.url, in: folder)
                guard !Task.isCancelled else { return }
                shownWatching.append(item)
            }
            let used = Set(shownFavorites.compactMap(\.image) + shownWatching.compactMap(\.image))
            Self.removeUnused(in: folder, keeping: used)
            store.save(ShelfFavorites(items: shownFavorites))
            store.save(ShelfWatching(items: shownWatching))
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }

    /// The tile `name` in `folder` for the site of `url`, rendered when it is not there yet; nil
    /// when it could not be made.
    private func tile(named name: String, url: URL, in folder: URL) async -> String? {
        let file = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: file.path) {
            let icon = await FaviconStore.shared.image(for: url, allowsNetwork: true)
            guard !Task.isCancelled else { return nil }
            if let png = renderTile(for: url, icon: icon) { try? png.write(to: file) }
        }
        return FileManager.default.fileExists(atPath: file.path) ? name : nil
    }

    private func renderTile(for url: URL, icon: UIImage?) -> Data? {
        let renderer = ImageRenderer(content: ShelfTile(host: URLResolver.displayHost(url), icon: icon))
        renderer.scale = 1
        return renderer.uiImage?.pngData()
    }

    /// Stable per key, so tiles are only rendered once.
    private static func fileName(for key: String) -> String {
        let hash = key.unicodeScalars.reduce(UInt64(5381)) {
            ($0 << 5) &+ $0 &+ UInt64($1.value)
        }
        return String(hash, radix: 16) + ".png"
    }

    private static func removeUnused(in folder: URL, keeping names: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !names.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}

/// A 16:9 Top Shelf tile: the site's colour with its icon in a white rounded square.
private struct ShelfTile: View {
    let host: String
    let icon: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.color(for: host).gradient)
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
            RoundedRectangle(cornerRadius: 56, style: .continuous)
                .fill(.white)
                .frame(width: 240, height: 240)
                .shadow(color: .black.opacity(0.3), radius: 24, y: 12)
            if let icon {
                Image(uiImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 150, height: 150)
            } else {
                Text(String(host.first ?? "W").uppercased())
                    .font(.system(size: 130, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.color(for: host))
            }
        }
        .frame(width: 800, height: 450)
    }
}
