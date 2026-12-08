//
//  ShelfPictureName.swift
//  BrowserCore
//
//  The file name of a Top Shelf picture (`TopShelfPublisher` in the app). tvOS keeps a shelf picture
//  by its address and does not read the file again, and the publisher draws a picture only when no
//  file has its name, so the name must change whenever what the picture shows changes. Until
//  2026-12-08 a site's tile was named by its host alone, so a tile drawn before the site's icon
//  arrived kept its monogram (docs/bugs/2026-12-07-top-shelf-tile-keeps-monogram.md).
//

import Foundation

/// What a tile drawn from its site shows in the middle.
public enum ShelfTileIcon: Equatable, Sendable {
    /// No icon yet: the site's monogram. The next publish looks for an icon again.
    case monogram
    /// The site icon, by the SHA-256 of its PNG.
    case siteIcon(digest: String)
    /// The favourite's large icon from the site's manifest (`FavoriteIcon`): its file, which is
    /// named by its PNG's hash, and the site's colour behind it.
    case large(file: String, color: String?)

    /// A site icon's mark, from its PNG.
    public static func siteIcon(png: Data) -> ShelfTileIcon {
        .siteIcon(digest: String(RuleListIdentifier.sha256(png).prefix(16)))
    }

    var mark: String {
        switch self {
        case .monogram: "monogram"
        case .siteIcon(let digest): "icon:" + digest
        case .large(let file, let color): "large:\(file):\(color ?? "")"
        }
    }
}

public enum ShelfPictureName {
    /// The name for a picture described by `seed` (its kind, and the host or the snapshot it is
    /// drawn from, with any caption), drawn in `version`. `icon` is what a tile drawn from its site
    /// shows, nil for a picture of a page's snapshot.
    public static func make(seed: String, icon: ShelfTileIcon?, version: Int, jpeg: Bool) -> String {
        var key = "\(version)\n" + seed
        if let icon { key += "\n" + icon.mark }
        return hash(key) + (jpeg ? ".jpg" : ".png")
    }

    /// Stable per key, so a picture is drawn once.
    private static func hash(_ key: String) -> String {
        let hash = key.unicodeScalars.reduce(UInt64(5381)) {
            ($0 << 5) &+ $0 &+ UInt64($1.value)
        }
        return String(hash, radix: 16)
    }
}
