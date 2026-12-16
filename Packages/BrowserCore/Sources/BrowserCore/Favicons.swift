//
//  Favicons.swift
//  BrowserCore
//
//  Where a site's icon comes from and where the app keeps it. Icons come from the site itself,
//  never from a third-party favicon service, so no one else learns which sites are on the TV.
//

import CryptoKit
import Foundation

/// A `<link rel="icon">` or `<link rel="apple-touch-icon">` the page declares, as the page
/// script reports it (`href` already resolved against the page by the engine).
public struct DeclaredIcon: Codable, Equatable, Sendable {
    public var href: String
    public var rel: String
    public var sizes: String
    public var type: String

    public init(href: String, rel: String, sizes: String = "", type: String = "") {
        self.href = href
        self.rel = rel
        self.sizes = sizes
        self.type = type
    }
}

public enum FaviconSource {
    /// The site an icon belongs to: scheme, host and port, lowercased. Nil for anything that
    /// is not an http(s) page.
    public static func siteKey(for url: URL) -> String? {
        guard let origin = url.webOrigin else { return nil }
        return origin.absoluteString.lowercased()
    }

    /// The URLs to try for `pageURL`'s icon, best first: the icon the page declares (when it is
    /// usable), then `/apple-touch-icon.png` and `/favicon.ico` on the page's own origin.
    public static func candidates(for pageURL: URL, declared: URL? = nil) -> [URL] {
        guard let origin = pageURL.webOrigin else { return [] }
        var urls: [URL] = []
        if let declared, isUsable(declared, on: pageURL) { urls.append(declared) }
        for path in ["apple-touch-icon.png", "favicon.ico"] {
            let url = origin.appending(path: path)
            if !urls.contains(url) { urls.append(url) }
        }
        return urls
    }

    /// The best icon among those a page declares: an Apple touch icon first (it is drawn for a
    /// home screen, like a TV tile), then the largest. SVG is skipped because UIImage cannot
    /// draw it, and so is anything that is not http(s) or that an https page would fetch over
    /// plain http.
    public static func bestDeclaredIcon(_ icons: [DeclaredIcon], pageURL: URL) -> URL? {
        var best: (url: URL, score: Int)?
        for icon in icons {
            let rel = icon.rel.lowercased().split(separator: " ").map(String.init)
            let isTouchIcon = rel.contains { $0.hasPrefix("apple-touch-icon") }
            guard isTouchIcon || rel.contains("icon"),
                !icon.type.lowercased().contains("svg"),
                let url = URL(string: icon.href, relativeTo: pageURL)?.absoluteURL,
                !url.path.lowercased().hasSuffix(".svg"),
                isUsable(url, on: pageURL)
            else { continue }
            let score = (isTouchIcon ? 10_000 : 0) + largestSize(icon.sizes)
            if score > best?.score ?? -1 { best = (url, score) }
        }
        return best?.url
    }

    /// http(s) only, and never a plain-http icon for an https page.
    static func isUsable(_ icon: URL, on page: URL) -> Bool {
        guard let scheme = icon.scheme?.lowercased(), scheme == "http" || scheme == "https", icon.host() != nil
        else { return false }
        return !(scheme == "http" && page.scheme?.lowercased() == "https")
    }

    /// "16x16 32x32" gives 32; "any" or nothing gives 0.
    private static func largestSize(_ sizes: String) -> Int {
        sizes.lowercased().split(separator: " ")
            .compactMap { $0.split(separator: "x").first.flatMap { Int($0) } }
            .max() ?? 0
    }
}

/// A small folder of site icons, one file per site. It lives in Caches, so the system may empty
/// it at any time; the app then fetches the icons again.
public struct FaviconDiskCache: Sendable {
    public let directory: URL
    public let limit: Int

    public init(directory: URL, limit: Int = 200) {
        self.directory = directory
        self.limit = limit
    }

    public func data(forSite key: String) -> Data? {
        try? Data(contentsOf: fileURL(forSite: key))
    }

    /// Writes the icon, then drops the oldest files beyond `limit`.
    public func store(_ data: Data, forSite key: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(forSite: key), options: .atomic)
        prune()
    }

    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Removes every file but the icons of `sites` (keys as `FaviconSource.siteKey` makes them):
    /// Clear History keeps the icons of favourites and bookmarks and drops the rest, since a file
    /// name is a hash anyone can compute from a list of sites.
    public func removeAll(keeping sites: Set<String>) {
        let kept = Set(sites.map { fileURL(forSite: $0).lastPathComponent })
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// The file name is a hash, so the folder does not list the sites in plain text.
    public func fileURL(forSite key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: digest + ".png")
    }

    private func prune() {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard
            let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: keys),
            files.count > limit
        else { return }
        let dated = files.map { file in
            (file, (try? file.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast)
        }
        for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - limit) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
