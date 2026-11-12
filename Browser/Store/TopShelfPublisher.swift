//
//  TopShelfPublisher.swift
//  Browser
//
//  Keeps the Top Shelf in step with your favourites: renders a tile for each one into the
//  App Group shared with the Top Shelf extension (`ShelfStore`) and tells tvOS the shelf changed.
//  Only the active profile's, and only when `ShelfFavorites.mayShow` allows it; otherwise the
//  shelf is cleared (`ProfileContext.updateTopShelf`).
//

import BrowserCore
import Observation
import SwiftUI
import TVServices

@MainActor
final class TopShelfPublisher {
    static let shared = TopShelfPublisher()

    private var observation: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    private let maxItems = 12

    /// Publishes the favourites a second after it starts, and again after every change once they
    /// have been still for a second.
    func start(library: LibraryStore) {
        observation?.cancel()
        observation = Task { [weak self, maxItems] in
            var last: [ShelfFavorites.Item]?
            let favorites = Observations {
                library.favorites.prefix(maxItems).map { ShelfFavorites.Item(title: $0.title, url: $0.url) }
            }
            for await items in favorites where items != last {
                last = items
                self?.publish(items)
            }
        }
    }

    /// Guest, or a profile with a PIN: nothing of it reaches the Top Shelf, and what another
    /// profile published goes too, so the shelf shows tvOS's empty state.
    func clear() {
        observation?.cancel()
        observation = nil
        publishTask?.cancel()
        publishTask = nil
        ShelfStore.group()?.clear()
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    private func publish(_ items: [ShelfFavorites.Item]) {
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            guard let store = ShelfStore.group() else { return }
            let folder = store.folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var published: [ShelfFavorites.Item] = []
            for var item in items {
                let name = Self.fileName(for: item.url)
                let file = folder.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: file.path) {
                    let icon = await FaviconStore.shared.image(for: item.url, allowsNetwork: true)
                    guard !Task.isCancelled else { return }
                    if let png = self?.renderTile(for: item.url, icon: icon) { try? png.write(to: file) }
                }
                if FileManager.default.fileExists(atPath: file.path) { item.image = name }
                published.append(item)
            }
            guard !Task.isCancelled else { return }
            Self.removeUnused(in: folder, keeping: Set(published.compactMap(\.image)))
            store.save(ShelfFavorites(items: published))
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }

    private func renderTile(for url: URL, icon: UIImage?) -> Data? {
        let renderer = ImageRenderer(content: ShelfTile(host: URLResolver.displayHost(url), icon: icon))
        renderer.scale = 1
        return renderer.uiImage?.pngData()
    }

    /// Stable per site, so tiles are only rendered once.
    private static func fileName(for url: URL) -> String {
        let hash = url.normalizedForComparison.unicodeScalars.reduce(UInt64(5381)) {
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
