//
//  SiteMonogram.swift
//  BrowserCore
//
//  What a site tile shows before its icon arrives, or when it has none (DESIGN.md, Colors): the
//  site's first letter on one of the eight `monogram-*` colours, in black or white by contrast, or
//  a globe on `monogram-neutral` for a host that is not a name (an IP address, `localhost`). The
//  app's tiles and the Top Shelf's pictures both read it, so a site has one look everywhere.
//

import Foundation

public enum SiteMonogram: Equatable, Sendable {
    case letter(String, ColorToken)
    case globe

    /// The monogram for `host` as the tiles show it (`URLResolver.displayHost`: no "www.").
    public static func of(host: String) -> SiteMonogram {
        guard isName(host), let first = host.first else { return .globe }
        return .letter(String(first).uppercased(), token(forSeed: host))
    }

    /// The colour a host's tile takes: a stable pick from the eight monogram colours, so a site
    /// keeps its colour from one launch to the next.
    public static func token(forSeed seed: String) -> ColorToken {
        let hash = seed.unicodeScalars.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1.value) }
        return ColorToken.monograms[Int(hash.magnitude % UInt(ColorToken.monograms.count))]
    }

    /// False for what is not a name people recognise: an IPv4 or IPv6 address, `localhost`. Such a
    /// host would show a coloured digit; it gets the globe.
    public static func isName(_ host: String) -> Bool {
        let host = host.lowercased()
        if host.isEmpty || host == "localhost" || host.hasSuffix(".localhost") { return false }
        if host.contains(":") || host.hasPrefix("[") { return false }
        if host.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) { return false }
        return true
    }

    /// The tile's background.
    public var background: ColorToken {
        switch self {
        case .letter(_, let token): token
        case .globe: .monogramNeutral
        }
    }

    /// Whether the letter or globe is drawn black: where white would not reach 3:1 on the
    /// background, as for a label on the accent (`AccentTheme.labelIsDark`).
    public func labelIsDark(in appearance: DesignAppearance = .dark) -> Bool {
        let background = background[appearance]
        let contrastWithWhite = (1.0 + 0.05) / (background.luminance + 0.05)
        return contrastWithWhite < 3
    }

    /// The tile as the phone remote draws a favourite (docs/remote.md, The panel), so a site looks
    /// the same on the phone as on the TV's start page: the letter (nil for the globe), the
    /// background as `#RRGGBB` and whether the letter is black, all as the TV's Dark draws them.
    public var phoneTile: PhoneTile {
        let color = background[.dark]
        let letter: String? =
            switch self {
            case .letter(let letter, _): letter
            case .globe: nil
            }
        return PhoneTile(
            letter: letter, color: String(format: "#%02X%02X%02X", color.red, color.green, color.blue),
            darkInk: labelIsDark(in: .dark))
    }

    public struct PhoneTile: Equatable, Sendable {
        public let letter: String?
        public let color: String
        public let darkInk: Bool
    }

    /// A site icon smaller than this many pixels is too small to stand alone on a tile: at its own
    /// size it would be a speck, and enlarged it would be soft.
    public static let smallestIconPixels = 64.0

    /// The side to draw a site's icon on a Top Shelf tile: at its own size and no larger (DESIGN.md,
    /// Top Shelf: never a small icon enlarged), at most `room`. A large icon, drawn for a home screen,
    /// takes the room. Nil where the icon is too small: the tile shows the monogram instead.
    public static func iconSide(pixels: Double, room: Double, isLarge: Bool) -> Double? {
        if isLarge { return room }
        guard pixels >= smallestIconPixels else { return nil }
        return min(pixels, room)
    }
}
