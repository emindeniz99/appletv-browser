//
//  FaviconStore.swift
//  Browser
//
//  Site icons for tiles, tab cards, history rows and the Top Shelf. Each icon is fetched from
//  the site itself (see FaviconSource in BrowserCore) over the app's ephemeral session, shrunk
//  to a small PNG and kept in Caches/Favicons. A private tab never fetches or stores an icon.
//

import BrowserCore
import UIKit

final class FaviconStore {
    static let shared = FaviconStore()

    /// Largest icon kept, in pixels: enough for a Top Shelf tile's 150-point icon.
    private let maxPixels: CGFloat = 180
    /// Responses larger than this are not icons.
    private let maxBytes = 512 * 1024

    private let session = URLSession(configuration: .browserEphemeral)
    private let disk: FaviconDiskCache?
    private var memory: [String: UIImage] = [:]
    /// Sites that had no usable icon this session, so views do not ask again on every redraw.
    private var missing: Set<String> = []
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    init() {
        disk = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            .map { FaviconDiskCache(directory: $0.appending(path: "Favicons", directoryHint: .isDirectory)) }
    }

    /// The icon already on hand for `url`'s site, without any network request.
    func cachedImage(for url: URL) -> UIImage? {
        guard let key = FaviconSource.siteKey(for: url) else { return nil }
        if let image = memory[key] { return image }
        guard let data = disk?.data(forSite: key), let image = UIImage(data: data) else { return nil }
        memory[key] = image
        return image
    }

    /// The icon for `url`'s site: from the cache, or, when `allowsNetwork` is true, fetched from
    /// the site. Private tabs pass false.
    func image(for url: URL, allowsNetwork: Bool) async -> UIImage? {
        if let cached = cachedImage(for: url) { return cached }
        guard allowsNetwork, let key = FaviconSource.siteKey(for: url), !missing.contains(key) else { return nil }
        return await fetch(key: key, candidates: FaviconSource.candidates(for: url))
    }

    /// Called after a normal tab loads a page: fetches the site's icon, trying the one the page
    /// declares first, unless the site already has one.
    func pageDidLoad(_ url: URL, declaredIcon: URL?) {
        guard cachedImage(for: url) == nil, let key = FaviconSource.siteKey(for: url) else { return }
        guard declaredIcon != nil || !missing.contains(key) else { return }
        Task { _ = await fetch(key: key, candidates: FaviconSource.candidates(for: url, declared: declaredIcon)) }
    }

    /// Forgets every icon, on disk and in memory (Clear Cookies & Website Data).
    func removeAll() async {
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        memory.removeAll()
        missing.removeAll()
        disk?.removeAll()
        await session.reset()
    }

    private func fetch(key: String, candidates: [URL]) async -> UIImage? {
        if let running = inFlight[key] { return await running.value }
        let task = Task { [session, maxBytes, maxPixels] () -> UIImage? in
            for url in candidates {
                var request = URLRequest(url: url, timeoutInterval: 6)
                request.httpShouldHandleCookies = false
                guard !Task.isCancelled,
                    let (data, response) = try? await session.data(for: request),
                    (response as? HTTPURLResponse)?.statusCode == 200, data.count <= maxBytes,
                    let image = UIImage(data: data), image.size.width >= 16, image.size.height >= 16
                else { continue }
                return Self.shrink(image, maxPixels: maxPixels)
            }
            return nil
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        guard !task.isCancelled else { return nil }
        if let image, let png = image.pngData() {
            memory[key] = image
            disk?.store(png, forSite: key)
        } else {
            missing.insert(key)
        }
        return image
    }

    /// Redraws the icon at most `maxPixels` square, which also turns any format into a plain
    /// bitmap before it is written to disk.
    private static func shrink(_ image: UIImage, maxPixels: CGFloat) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let factor = min(1, maxPixels / max(pixels.width, pixels.height))
        let size = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
