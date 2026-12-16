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

    /// A whole fetch, redirects and body, takes at most 15 s (`CappedFetch`).
    private let session = URLSession(configuration: .browserEphemeral(resourceTimeout: 15))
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

    /// Forgets every icon but those of `pages`' sites, on disk and in memory (Clear History and
    /// Clear History On Exit, which keep the icons of favourites and bookmarks). The folder's file
    /// names are a hash of each site, which anyone can compute from a list of sites, so the icons
    /// of the sites visited go with the history
    /// (docs/bugs/2026-12-17-site-icons-outlive-clear-history.md).
    func removeAll(keeping pages: [URL]) {
        let kept = Set(pages.compactMap(FaviconSource.siteKey))
        for (key, task) in inFlight where !kept.contains(key) {
            task.cancel()
            inFlight[key] = nil
        }
        memory = memory.filter { kept.contains($0.key) }
        missing.removeAll()
        disk?.removeAll(keeping: kept)
    }

    /// The first of `candidates` that downloads as an image at least `minPixels` on each side,
    /// redrawn at most `maxPixels` square: the same session, size limit and no cookies as site
    /// icons. Favourite icons (`FavoriteIconStore`) come through here too.
    func firstImage(of candidates: [URL], minPixels: CGFloat = 16, maxPixels: CGFloat) async -> UIImage? {
        for url in candidates {
            guard !Task.isCancelled, let data = await download(url, maxBytes: maxBytes),
                let image = UIImage(data: data),
                image.size.width * image.scale >= minPixels, image.size.height * image.scale >= minPixels
            else { continue }
            return Self.shrink(image, maxPixels: maxPixels)
        }
        return nil
    }

    /// The body of `url` when it answers 200 with at most `maxBytes`, over the icon session:
    /// ephemeral, no cookies sent or kept. Nil otherwise; a larger body is stopped at the cap.
    func download(_ url: URL, maxBytes: Int) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.httpShouldHandleCookies = false
        guard let (data, response) = try? await CappedFetch.data(for: request, session: session, maxBytes: maxBytes),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    private func fetch(key: String, candidates: [URL]) async -> UIImage? {
        if let running = inFlight[key] { return await running.value }
        let task = Task { [maxPixels] () -> UIImage? in
            await self.firstImage(of: candidates, maxPixels: maxPixels)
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
