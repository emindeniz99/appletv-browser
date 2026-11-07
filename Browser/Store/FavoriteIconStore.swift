//
//  FavoriteIconStore.swift
//  Browser
//
//  Large icons for favourites, from the site's web app manifest or its apple-touch-icon
//  (`WebAppManifest` in BrowserCore). When a normal tab finishes loading a page of a site that has
//  a favourite, the page reports where its manifest and touch icons are; the manifest is fetched
//  from the page's own origin and the best icon through FaviconStore's session (no cookies), once
//  per site and launch. The image goes to Caches/FavoriteIcons under its hash, and the favourite
//  keeps the hash, the site's colour and its short name (`FavoriteIcon`). A private tab never
//  calls this.
//

import BrowserCore
import UIKit

final class FavoriteIconStore {
    static let shared = FavoriteIconStore()

    private let cache: FavoriteIconCache?
    private var memory: [String: UIImage] = [:]
    /// Sites (`FaviconSource.siteKey`) whose icon was refreshed in this launch: a site is asked
    /// once per launch, not at every page it loads.
    private var refreshed: Set<String> = []

    init() {
        cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            .map { FavoriteIconCache(directory: $0.appending(path: "FavoriteIcons", directoryHint: .isDirectory)) }
    }

    /// The icon stored as `file`, or nil when it is not on disk (Caches emptied): the tile then
    /// shows the favicon until the site is visited again.
    func image(file: String) -> UIImage? {
        if let image = memory[file] { return image }
        guard let data = cache?.data(file: file), let image = UIImage(data: data) else { return nil }
        memory[file] = image
        return image
    }

    /// Whether a normal tab that finished loading `page` should report its manifest: a favourite
    /// is on the page's origin, and the site was not refreshed in this launch (unless `force`,
    /// as when the page was just made a favourite).
    func wants(_ page: URL, force: Bool = false) -> Bool {
        guard let site = FaviconSource.siteKey(for: page),
            LibraryStore.shared.bookmarks.contains(where: { FavoriteIcon.applies(to: $0.url, page: page) })
        else { return false }
        return force || !refreshed.contains(site)
    }

    /// Reads the site's manifest (when the page links one on its own origin), picks the best tile
    /// icon among it and the page's touch icons, and gives it to the page's favourites. Keeps
    /// what they had when nothing usable comes back.
    func refresh(page: URL, manifest href: String?, declared: [DeclaredIcon]) async {
        guard let site = FaviconSource.siteKey(for: page) else { return }
        refreshed.insert(site)
        var manifestURL: URL?
        var manifest = WebAppManifest()
        if let href, let url = URL(string: href, relativeTo: page)?.absoluteURL, WebAppManifest.mayFetch(url, for: page)
        {
            if let data = await FaviconStore.shared.download(url, maxBytes: WebAppManifest.maxBytes),
                let read = WebAppManifest.parse(data)
            {
                manifestURL = url
                manifest = read
            } else {
                Diagnostics.log(
                    .storage, "Favourite icon: no usable manifest at \(DiagnosticsLog.page(url, isPrivate: false))")
            }
        }
        let candidates = manifest.tileIconCandidates(manifestURL: manifestURL, page: page, touchIcons: declared)
        guard !candidates.isEmpty,
            let image = await FaviconStore.shared.firstImage(
                of: candidates, minPixels: CGFloat(WebAppManifest.minimumTileIcon),
                maxPixels: CGFloat(FavoriteIcon.maxPixels)),
            let png = image.pngData(), let cache
        else { return }
        let file = cache.store(png)
        memory[file] = image
        let icon = FavoriteIcon(file: file, color: manifest.themeColor?.hex, name: manifest.tileName)
        if !LibraryStore.shared.setIcon(icon, forPage: page) {
            Diagnostics.log(.storage, "Favourite icon for \(site) left out: the favourites' share is full")
        }
    }

    /// Removes the image files no favourite refers to.
    func prune(keeping files: Set<String>) {
        cache?.prune(keeping: files)
        memory = memory.filter { files.contains($0.key) }
    }
}
