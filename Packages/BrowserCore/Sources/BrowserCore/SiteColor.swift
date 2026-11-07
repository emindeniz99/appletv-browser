//
//  SiteColor.swift
//  BrowserCore
//
//  A site's own colour (its `theme-color`, else the colour WebKit draws behind the page, or a web
//  app manifest's `theme_color`), and whether the browser's chrome can wear it. The menu's header
//  takes it as its background with a foreground chosen for contrast; a colour so light or so dark
//  that it would read as a plain white or black band leaves the default look instead.
//

import Foundation

/// An opaque sRGB colour, components 0...1.
public struct SiteColor: Equatable, Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    /// Nil for a colour that is mostly transparent (alpha under 0.5) or not a number: such a
    /// page has no colour of its own to show. Components outside 0...1 (extended sRGB) are held
    /// to it.
    public init?(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        guard [red, green, blue, alpha].allSatisfy(\.isFinite), alpha >= 0.5 else { return nil }
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    /// `#rgb`, `#rgba`, `#rrggbb` or `#rrggbbaa` (CSS hex notation, as a manifest's
    /// `theme_color` usually is). Nil for anything else, named colours included.
    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces).lowercased()
        guard text.hasPrefix("#") else { return nil }
        text.removeFirst()
        guard [3, 4, 6, 8].contains(text.count), text.allSatisfy(\.isHexDigit) else { return nil }
        if text.count <= 4 { text = String(text.flatMap { [$0, $0] }) }
        var values: [Double] = []
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
            values.append(Double(byte) / 255)
            index = next
        }
        self.init(red: values[0], green: values[1], blue: values[2], alpha: values.count == 4 ? values[3] : 1)
    }

    /// `#rrggbb`, 7 characters: how a favourite keeps its site's colour.
    public var hex: String {
        let bytes = [red, green, blue].map { Int(($0 * 255).rounded()) }
        return "#" + bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// WCAG 2 relative luminance: 0 for black, 1 for white.
    public var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2 contrast ratio with a colour of luminance `other`, 1 to 21.
    public func contrast(withLuminance other: Double) -> Double {
        let (light, dark) = luminance > other ? (luminance, other) : (other, luminance)
        return (light + 0.05) / (dark + 0.05)
    }

    /// Text and icons on the colour: white or black, whichever contrasts more.
    public enum Foreground: Sendable {
        case light, dark
    }

    public var foreground: Foreground {
        contrast(withLuminance: 1) >= contrast(withLuminance: 0) ? .light : .dark
    }

    /// Above this the colour is a white or near-white page background (most pages): a white band
    /// in the dark menu would only glare.
    public static let lightestTint = 0.8
    /// Below this the colour is black or near-black, which the menu already is.
    public static let darkestTint = 0.015

    /// Whether the chrome should wear this colour. Between the two limits the better of white
    /// and black text has a contrast of at least 4.58 (the worst case, where both are equal, is
    /// near luminance 0.18), above WCAG's 4.5 for body text.
    public var isTint: Bool { luminance <= Self.lightestTint && luminance >= Self.darkestTint }

    /// The colour the chrome wears for a page: the first of `candidates` (the page's theme
    /// colour, then the colour behind it) that is present, else nil. A present colour that is too
    /// light or too dark gives nil rather than falling through to the next one: the page chose it.
    public static func tint(_ candidates: SiteColor?...) -> SiteColor? {
        guard let first = candidates.compactMap({ $0 }).first, first.isTint else { return nil }
        return first
    }
}
