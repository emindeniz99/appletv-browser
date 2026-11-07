//
//  WebAppManifest.swift
//  BrowserCore
//
//  A site's web app manifest (`<link rel="manifest">`), read for its favourites: the large icon a
//  site draws for home screens, its short name and its colour, so a favourite's tile shows the
//  site's own artwork instead of a 16-pixel favicon. The page tells the browser where the
//  manifest is; the browser fetches it itself, from the page's own origin only, without cookies.
//

import CryptoKit
import Foundation

public struct WebAppManifest: Equatable, Sendable {
    public struct Icon: Equatable, Sendable {
        public var src: String
        public var sizes: String
        public var type: String
        public var purpose: String

        public init(src: String, sizes: String = "", type: String = "", purpose: String = "") {
            self.src = src
            self.sizes = sizes
            self.type = type
            self.purpose = purpose
        }
    }

    public var name: String?
    public var shortName: String?
    public var themeColor: SiteColor?
    public var icons: [Icon]

    public init(name: String? = nil, shortName: String? = nil, themeColor: SiteColor? = nil, icons: [Icon] = []) {
        self.name = name
        self.shortName = shortName
        self.themeColor = themeColor
        self.icons = icons
    }

    /// Larger than this is not a manifest (a typical one is under 2 KB).
    public static let maxBytes = 64 * 1024
    /// Icons read from one manifest; the rest are ignored.
    public static let maxIcons = 40

    /// Reads a manifest as sites write them: a field of the wrong type is skipped, not fatal,
    /// since one bad field should not cost the icon. Nil for anything that is not a JSON object
    /// or is larger than `maxBytes`.
    public static func parse(_ data: Data) -> WebAppManifest? {
        guard data.count <= maxBytes,
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        func text(_ key: String) -> String? {
            guard let value = object[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let icons = (object["icons"] as? [Any] ?? []).prefix(maxIcons).compactMap { item -> Icon? in
            guard let icon = item as? [String: Any], let src = icon["src"] as? String, !src.isEmpty else { return nil }
            return Icon(
                src: src, sizes: icon["sizes"] as? String ?? "", type: icon["type"] as? String ?? "",
                purpose: icon["purpose"] as? String ?? "")
        }
        return WebAppManifest(
            name: text("name"), shortName: text("short_name"),
            themeColor: text("theme_color").flatMap(SiteColor.init(hex:)),
            icons: icons)
    }

    /// Whether the browser fetches the manifest at `manifest` for the page at `page`: http(s),
    /// on the page's own origin (scheme, host and port), never plain http from an https page.
    /// A manifest elsewhere is left alone rather than sending the page's address to another host.
    public static func mayFetch(_ manifest: URL, for page: URL) -> Bool {
        guard let origin = manifest.webOrigin, let pageOrigin = page.webOrigin else { return false }
        return origin == pageOrigin
    }

    /// The smallest edge an icon must have for a favourite's tile to use it instead of the
    /// favicon. Manifests are asked for at least 192 (the spec's and every browser's install
    /// size); an apple-touch-icon is usually 180.
    public static let minimumTileIcon = 120

    /// The icons to try for the favourite's tile, best first, as absolute URLs: the manifest's
    /// square icons of at least 192 pixels ("any" before "maskable", whose art sits inside a
    /// safe zone), then the page's apple-touch-icons (largest first), then the manifest's other
    /// raster icons of at least `minimumTileIcon`. SVG is left out (UIImage cannot draw it), and
    /// so is a monochrome icon, an http icon on an https page, and anything not http(s).
    /// `touchIcons` are what the page declares (`DeclaredIcon`), resolved against `page`;
    /// manifest icons resolve against `manifestURL`.
    public func tileIconCandidates(manifestURL: URL?, page: URL, touchIcons: [DeclaredIcon]) -> [URL] {
        var ranked: [(url: URL, tier: Int, size: Int)] = []
        if let manifestURL {
            for icon in icons {
                let purposes = Set(icon.purpose.lowercased().split(separator: " ").map(String.init))
                let isAny = purposes.isEmpty || purposes.contains("any")
                let isMaskable = purposes.contains("maskable")
                guard isAny || isMaskable, !Self.isVector(type: icon.type, src: icon.src),
                    let url = URL(string: icon.src, relativeTo: manifestURL)?.absoluteURL,
                    FaviconSource.isUsable(url, on: page)
                else { continue }
                let (size, square) = Self.largestSize(icon.sizes)
                if square && size >= 192 {
                    ranked.append((url, isAny ? 0 : 1, size))
                } else if size >= Self.minimumTileIcon {
                    ranked.append((url, 3, size))
                }
            }
        }
        for icon in touchIcons {
            let rel = icon.rel.lowercased().split(separator: " ").map(String.init)
            guard rel.contains(where: { $0.hasPrefix("apple-touch-icon") }),
                !Self.isVector(type: icon.type, src: icon.href),
                let url = URL(string: icon.href, relativeTo: page)?.absoluteURL, FaviconSource.isUsable(url, on: page)
            else { continue }
            // A touch icon without sizes is 180 by Apple's convention.
            let (size, _) = Self.largestSize(icon.sizes)
            ranked.append((url, 2, size == 0 ? 180 : size))
        }
        // Within a tier: the smallest at or above 256 pixels (what the tile keeps, `maxPixels`),
        // else the largest. A larger download would only be shrunk.
        func key(_ size: Int) -> Int { size >= FavoriteIcon.maxPixels ? size : 100_000 - size }
        var seen = Set<URL>()
        return ranked.sorted { ($0.tier, key($0.size)) < ($1.tier, key($1.size)) }.map(\.url)
            .filter { seen.insert($0).inserted }
    }

    /// The name for a favourite's tile: the short name, made for "where there is not enough
    /// space for the full name", else the name; at most `FavoriteIcon.maxNameLength` characters.
    public var tileName: String? {
        guard let name = shortName ?? name else { return nil }
        return String(name.prefix(FavoriteIcon.maxNameLength))
    }

    private static func isVector(type: String, src: String) -> Bool {
        type.lowercased().contains("svg") || (URL(string: src)?.path.lowercased().hasSuffix(".svg") ?? false)
    }

    /// "48x48 512x512" gives (512, true); "512x256" (512, false); "any" or nothing (0, false).
    private static func largestSize(_ sizes: String) -> (Int, Bool) {
        var best = (0, false)
        for entry in sizes.lowercased().split(separator: " ") {
            let parts = entry.split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            let size = max(parts[0], parts[1])
            if size > best.0 { best = (size, parts[0] == parts[1]) }
        }
        return best
    }
}

/// What a favourite keeps of its site's manifest, in its bookmark record. Short coding keys, so
/// a record with one costs about 60 bytes more and 1,500 bookmarks still fit their share; the
/// image itself lives in Caches under `file` and may be lost, in which case the tile shows the
/// favicon until the site is visited again.
public struct FavoriteIcon: Codable, Equatable, Hashable, Sendable {
    /// The image file in the favourite icon cache: the first 16 hex digits of its PNG's SHA-256.
    public var file: String
    /// The site's colour, `#rrggbb`, drawn behind an icon with transparent parts.
    public var color: String?
    /// The site's short name for the tile, at most `maxNameLength` characters.
    public var name: String?

    public init(file: String, color: String? = nil, name: String? = nil) {
        self.file = file
        self.color = color
        self.name = name.map { String($0.prefix(Self.maxNameLength)) }
    }

    private enum CodingKeys: String, CodingKey {
        case file = "i"
        case color = "c"
        case name = "n"
    }

    /// Longest name kept: a tile shows about 16 characters, and the record stays small.
    public static let maxNameLength = 30
    /// Largest icon kept, in pixels: a 110-point tile on a 4K TV is 220 pixels.
    public static let maxPixels = 256

    /// The file name for an icon image: 16 hex digits of its SHA-256, so the same icon on two
    /// favourites is one file, and a changed icon is a new one.
    public static func fileName(for png: Data) -> String {
        SHA256.hash(data: png).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether a favourite at `favorite` takes the icon read on `page`: the same origin, as site
    /// icons are kept (`FaviconSource.siteKey`). A bookmark of www.bbc.com/news takes the icon
    /// read on any www.bbc.com page.
    public static func applies(to favorite: URL, page: URL) -> Bool {
        guard let site = FaviconSource.siteKey(for: favorite) else { return false }
        return site == FaviconSource.siteKey(for: page)
    }
}

/// The favourite icons' folder in Caches: one PNG per distinct icon, named by its hash
/// (`FavoriteIcon.fileName`). The system may empty it; files no favourite refers to are removed
/// whenever the favourites are saved.
public struct FavoriteIconCache: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func data(file: String) -> Data? {
        guard Self.isFileName(file) else { return nil }
        return try? Data(contentsOf: directory.appending(path: file + ".png"))
    }

    /// Writes `png` and returns its file name.
    @discardableResult
    public func store(_ png: Data) -> String {
        let file = FavoriteIcon.fileName(for: png)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? png.write(to: directory.appending(path: file + ".png"), options: .atomic)
        return file
    }

    /// Removes every file not in `keeping`.
    public func prune(keeping: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for file in files where !keeping.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// 16 hex digits, so a record from an older or damaged plist never names a path.
    private static func isFileName(_ file: String) -> Bool {
        file.count == 16 && file.allSatisfy(\.isHexDigit)
    }
}
