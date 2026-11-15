//
//  DesignTokens.swift
//  BrowserCore
//
//  Every colour, text style, radius, spacing, focus, motion and pointer value of DESIGN.md, in one
//  dependency-free file the app, the Top Shelf extension and the UIKit host read. DESIGN.md's front
//  matter is the contract and this file transcribes it: `DesignTokensTests` parses the front matter
//  and compares it with this file in both directions, so a value changed on one side only fails a
//  test. A change that needs a new colour, size or radius edits DESIGN.md in the same commit.
//
//  Colours come in pairs: the plain name is the Light value and `-dark` the Dark one. The app's
//  colours follow the appearance they are drawn in (`Theme`), and its windows stay forced Dark until
//  design stage 7 part B (docs/design/2026-11-12-safari-for-tvos.md).
//
//  Not here: `zoom.default-page-zoom` lives in `ZoomSteps` (SiteZooms.swift), next to the zoom
//  levels it must be one of; the parity test leaves that group to it. `TVDialog` keeps its own
//  numbers because it imitates the system alert (DESIGN.md, Tokens in code).
//

import Foundation

public enum DesignAppearance: Sendable {
    case light, dark
}

/// What `-WBAppearance light|dark|system` asks the windows to draw instead of the app's forced
/// appearance (docs/testing.md). The app stays Dark for its users until design stage 7 part B; the
/// flag lets the tests and the design checks see Light before then.
public enum AppearanceChoice: String, Sendable {
    case light, dark, system

    /// The appearance drawn: the choice, or the system's for `system`.
    public func resolved(system: DesignAppearance) -> DesignAppearance {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: system
        }
    }
}

/// An sRGB colour as DESIGN.md writes it: 8-bit channels and an alpha from 0 to 1.
public struct DesignColor: Equatable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    public let alpha: Double

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `0xRRGGBB`.
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(
            red: UInt8((hex >> 16) & 0xFF), green: UInt8((hex >> 8) & 0xFF), blue: UInt8(hex & 0xFF), alpha: alpha)
    }

    /// Channels from 0 to 1, as SwiftUI and UIKit take them.
    public var components: (red: Double, green: Double, blue: Double) {
        (Double(red) / 255, Double(green) / 255, Double(blue) / 255)
    }

    /// WCAG 2's relative luminance of the colour's RGB, ignoring its alpha.
    public var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let c = components
        return 0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
    }

    /// The colour drawn over an opaque `background`, as an opaque colour.
    public func composited(over background: DesignColor) -> DesignColor {
        func mix(_ top: UInt8, _ bottom: UInt8) -> UInt8 {
            UInt8((Double(top) * alpha + Double(bottom) * (1 - alpha)).rounded())
        }
        return DesignColor(
            red: mix(red, background.red), green: mix(green, background.green), blue: mix(blue, background.blue))
    }

    /// WCAG 2's contrast ratio, 1 to 21, of two opaque colours.
    public static func contrast(_ a: DesignColor, _ b: DesignColor) -> Double {
        (max(a.luminance, b.luminance) + 0.05) / (min(a.luminance, b.luminance) + 0.05)
    }
}

public struct DesignColorPair: Equatable, Sendable {
    public let light: DesignColor
    public let dark: DesignColor

    public subscript(appearance: DesignAppearance) -> DesignColor {
        appearance == .light ? light : dark
    }
}

/// How DESIGN.md spells a token's name: `accentOcean` is `accent-ocean`, `monogram1` `monogram-1`.
func designName(_ caseName: String) -> String {
    var name = ""
    var previous: Character?
    for character in caseName {
        if character.isUppercase {
            name += "-" + character.lowercased()
        } else if character.isNumber, let previous, !previous.isNumber {
            name += "-" + String(character)
        } else {
            name.append(character)
        }
        previous = character
    }
    return name
}

// MARK: - Colours

/// The `colors` group. The plain name is the Light value, `-dark` the Dark one.
public enum ColorToken: String, CaseIterable, Sendable {
    case primary, secondary, tertiary, neutral, labelDisabled, labelOnFocus, platterFocus
    case surfaceRaised, surfaceRaised2, surfacePrivate
    case chromeTint, chromeTintPrivate, chromeOpaque, fieldWell
    /// TEMPORARY (Design Options, design stage 7 part B): the lighter glass the owner compares on the
    /// TV. Leaves with `DesignOptions`.
    case chromeTintLighter, chromeTintPrivateLighter
    case hairline, hairlineContrast, scrimMedia, scrimModal, badgeDisc, shadowChrome, progressTrack
    case destructive, warning, favorite, positive
    case accentOcean, accentNebula, accentEmerald, accentSunset, accentRose
    case accentLavender, accentClassic, accentCrimson, accentSky, accentGold
    case monogram1, monogram2, monogram3, monogram4, monogram5, monogram6, monogram7, monogram8, monogramNeutral
    case pointerDisc, pointerEdge, linkRingOutline, linkRingInner

    /// The name in DESIGN.md's `colors` group (the Light value's; the Dark one adds `-dark`).
    public var designName: String { BrowserCore.designName(rawValue) }

    private static func rgb(_ hex: UInt32) -> DesignColor { DesignColor(hex: hex) }
    private static func rgba(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: Double) -> DesignColor {
        DesignColor(red: r, green: g, blue: b, alpha: a)
    }
    private static func pair(_ light: DesignColor, _ dark: DesignColor) -> DesignColorPair {
        DesignColorPair(light: light, dark: dark)
    }
    private static func same(_ color: DesignColor) -> DesignColorPair { DesignColorPair(light: color, dark: color) }

    public var pair: DesignColorPair {
        switch self {
        case .primary: Self.pair(Self.rgb(0x000000), Self.rgb(0xFFFFFF))
        case .secondary: Self.pair(Self.rgba(60, 60, 67, 0.78), Self.rgba(235, 235, 245, 0.60))
        case .tertiary: Self.pair(Self.rgb(0x0066D6), Self.rgb(0x0A85FF))
        case .neutral: Self.pair(Self.rgb(0xF2F2F7), Self.rgb(0x0B0B0D))
        case .labelDisabled: Self.pair(Self.rgba(60, 60, 67, 0.30), Self.rgba(235, 235, 245, 0.30))
        case .labelOnFocus: Self.same(Self.rgb(0x000000))
        case .platterFocus: Self.same(Self.rgb(0xFFFFFF))
        case .surfaceRaised: Self.pair(Self.rgb(0xFFFFFF), Self.rgb(0x1C1C1E))
        case .surfaceRaised2: Self.pair(Self.rgb(0xE5E5EA), Self.rgb(0x2C2C2E))
        case .surfacePrivate: Self.pair(Self.rgb(0xDCDCE0), Self.rgb(0x242426))
        case .chromeTint: Self.pair(Self.rgba(255, 255, 255, 0.60), Self.rgba(0, 0, 0, 0.60))
        case .chromeTintPrivate: Self.pair(Self.rgba(209, 209, 214, 0.72), Self.rgba(44, 44, 46, 0.72))
        case .chromeOpaque: Self.pair(Self.rgb(0xFFFFFF), Self.rgb(0x1C1C1E))
        case .chromeTintLighter: Self.pair(Self.rgba(255, 255, 255, 0.45), Self.rgba(0, 0, 0, 0.45))
        case .chromeTintPrivateLighter: Self.pair(Self.rgba(209, 209, 214, 0.55), Self.rgba(44, 44, 46, 0.55))
        case .fieldWell: Self.pair(Self.rgba(0, 0, 0, 0.06), Self.rgba(0, 0, 0, 0.28))
        case .hairline: Self.pair(Self.rgba(0, 0, 0, 0.12), Self.rgba(255, 255, 255, 0.16))
        case .hairlineContrast: Self.pair(Self.rgba(0, 0, 0, 0.60), Self.rgba(255, 255, 255, 0.60))
        case .scrimMedia: Self.same(Self.rgba(0, 0, 0, 0.35))
        case .scrimModal: Self.same(Self.rgba(0, 0, 0, 0.45))
        case .badgeDisc: Self.same(Self.rgba(0, 0, 0, 0.60))
        case .shadowChrome: Self.same(Self.rgba(0, 0, 0, 0.16))
        case .progressTrack: Self.pair(Self.rgba(255, 255, 255, 0.85), Self.rgba(0, 0, 0, 0.70))
        case .destructive: Self.pair(Self.rgb(0xC40012), Self.rgb(0xFF453A))
        case .warning: Self.pair(Self.rgb(0xC93400), Self.rgb(0xFF9F0A))
        case .favorite: Self.pair(Self.rgb(0xB25000), Self.rgb(0xFFD60A))
        case .positive: Self.pair(Self.rgb(0x1F7F36), Self.rgb(0x30D158))
        case .accentOcean: Self.pair(Self.rgb(0x0066D6), Self.rgb(0x0A85FF))
        case .accentNebula: Self.pair(Self.rgb(0x5856D6), Self.rgb(0x7A6BDE))
        case .accentEmerald: Self.pair(Self.rgb(0x1F7F36), Self.rgb(0x30D159))
        case .accentSunset: Self.pair(Self.rgb(0xB75000), Self.rgb(0xFF9E0A))
        case .accentRose: Self.pair(Self.rgb(0xCF176B), Self.rgb(0xFF2E91))
        case .accentLavender: Self.pair(Self.rgb(0x9B38D1), Self.rgb(0xBF59F2))
        case .accentClassic: Self.pair(Self.rgb(0x000000), Self.rgb(0xFFFFFF))
        case .accentCrimson: Self.pair(Self.rgb(0xD70015), Self.rgb(0xFF453A))
        case .accentSky: Self.pair(Self.rgb(0x0071A4), Self.rgb(0x64D2FF))
        case .accentGold: Self.pair(Self.rgb(0xA05A00), Self.rgb(0xFFD60A))
        case .monogram1: Self.same(Self.rgb(0xF2544F))
        case .monogram2: Self.same(Self.rgb(0xFF9E33))
        case .monogram3: Self.same(Self.rgb(0x33C773))
        case .monogram4: Self.same(Self.rgb(0x29A6F2))
        case .monogram5: Self.same(Self.rgb(0x8C6BFA))
        case .monogram6: Self.same(Self.rgb(0xED5CAD))
        case .monogram7: Self.same(Self.rgb(0x1ABDBD))
        case .monogram8: Self.same(Self.rgb(0xFAC733))
        case .monogramNeutral: Self.pair(Self.rgb(0x8E8E93), Self.rgb(0x48484A))
        case .pointerDisc: Self.same(Self.rgba(38, 38, 38, 0.55))
        case .pointerEdge: Self.same(Self.rgb(0xFFFFFF))
        case .linkRingOutline: Self.same(Self.rgba(0, 0, 0, 0.60))
        case .linkRingInner: Self.same(Self.rgb(0xFFFFFF))
        }
    }

    public subscript(appearance: DesignAppearance) -> DesignColor { pair[appearance] }

    /// The value drawn in `appearance`, with Increase Contrast on or off (DESIGN.md, Accessibility):
    /// under Increase Contrast `secondary` text is `primary` at 80% and an edge drawn in `hairline`
    /// is drawn in `hairline-contrast`. Every other token keeps its value.
    public func value(in appearance: DesignAppearance, increasedContrast: Bool) -> DesignColor {
        guard increasedContrast else { return self[appearance] }
        switch self {
        case .secondary:
            let primary = ColorToken.primary[appearance]
            return DesignColor(red: primary.red, green: primary.green, blue: primary.blue, alpha: 0.8)
        case .hairline: return ColorToken.hairlineContrast[appearance]
        default: return self[appearance]
        }
    }

    /// The eight monogram colours in order; a site's seed picks one.
    public static let monograms: [ColorToken] = [
        .monogram1, .monogram2, .monogram3, .monogram4, .monogram5, .monogram6, .monogram7, .monogram8,
    ]
}

// MARK: - Typography

/// The `typography` group: Apple's tvOS text styles. The app uses the system's styles
/// (`.font(.body)`, `UIFont.preferredFont(forTextStyle:)`), never a fixed size, so tvOS 27's Larger
/// Text reaches them; this table is what those styles must come to at the default size.
public enum TextStyleToken: String, CaseIterable, Sendable {
    case title1, title2, title2Bold, title3, headline, subtitle1, callout, body, caption1, caption2

    public static let fontFamily = "SF Pro"

    public var designName: String { BrowserCore.designName(rawValue) }

    /// Points.
    public var size: Double {
        switch self {
        case .title1: 76
        case .title2: 57
        case .title2Bold: 57
        case .title3: 48
        case .headline: 38
        case .subtitle1: 38
        case .callout: 31
        case .body: 29
        case .caption1: 25
        case .caption2: 23
        }
    }

    /// Points.
    public var lineHeight: Double {
        switch self {
        case .title1: 96
        case .title2: 66
        case .title2Bold: 66
        case .title3: 56
        case .headline: 46
        case .subtitle1: 46
        case .callout: 38
        case .body: 36
        case .caption1: 32
        case .caption2: 30
        }
    }

    /// CSS weight: 400 Regular, 500 Medium, 700 Bold.
    public var weight: Int {
        switch self {
        case .subtitle1: 400
        case .title2Bold: 700
        default: 500
        }
    }

    /// Nothing is smaller than Caption 2 (DESIGN.md, Typography).
    public static var smallestSize: Double { caption2.size }
}

// MARK: - Numbers

/// The `rounded` group, points. `full` is a capsule: half the height of whatever it rounds.
public enum RadiusToken: String, CaseIterable, Sendable {
    case none, sm, md, lg, xl, full

    public var designName: String { BrowserCore.designName(rawValue) }

    public var value: Double {
        switch self {
        case .none: 0
        case .sm: 8
        case .md: 16
        case .lg: 28
        case .xl: 40
        case .full: 9999
        }
    }

    /// A site icon's corner is its size times this (DESIGN.md, Shapes).
    public static let iconRatio = 0.24
}

/// The `spacing` group, points.
public enum SpacingToken: String, CaseIterable, Sendable {
    case xs, sm, md, lg, gutter, safeTop, safeSide, shelfGap, canvasWidth, canvasHeight
    case control, controlMin, controlInset, toolbarHeight, toolbarWidth, addressWidth, groupGap
    case readingPillHeight, sidebarWidth, sidebarPanelWidth, sidebarWidthNarrow, sidebarPanelWidthNarrow
    case toolbarWidthBesideSidebar, addressWidthMin, faviconRow, readingPillProgress
    case listColumn, menuWidth, rowHeight
    case settingsListWidth, settingsListTop, settingsPicture, settingsPictureTop, settingsSymbol, settingsAvatar
    case settingsExplanation
    case col2, col3, col4, col5, col6, col7, col8, col9

    public var designName: String { BrowserCore.designName(rawValue) }

    public var value: Double {
        switch self {
        case .xs: 4
        case .sm: 8
        case .md: 12
        case .lg: 24
        case .gutter: 40
        case .safeTop: 60
        case .safeSide: 80
        case .shelfGap: 100
        case .canvasWidth: 1920
        case .canvasHeight: 1080
        case .control: 66
        case .controlMin: 56
        case .controlInset: 54
        case .toolbarHeight: 90
        case .toolbarWidth: 1244
        case .addressWidth: 720
        case .groupGap: 28
        case .readingPillHeight: 48
        case .sidebarWidth: 560
        case .sidebarPanelWidth: 640
        case .sidebarWidthNarrow: 410
        case .sidebarPanelWidthNarrow: 490
        case .toolbarWidthBesideSidebar: 1140
        case .addressWidthMin: 560
        case .faviconRow: 40
        case .readingPillProgress: 4
        case .listColumn: 1160
        case .menuWidth: 560
        case .rowHeight: 66
        case .settingsListWidth: 780
        case .settingsListTop: 188
        case .settingsPicture: 540
        case .settingsPictureTop: 237
        case .settingsSymbol: 200
        case .settingsAvatar: 320
        case .settingsExplanation: 820
        case .col2: 860
        case .col3: 560
        case .col4: 410
        case .col5: 320
        case .col6: 260
        case .col7: 217
        case .col8: 184
        case .col9: 160
        }
    }
}

/// The `focus` group. Scales and opacities; Apple's own numbers are inferred (DESIGN.md).
public enum FocusToken: String, CaseIterable, Sendable {
    case scaleWide, scaleSquare, selectedWash, disabledOpacity

    public var designName: String { BrowserCore.designName(rawValue) }

    public var value: Double {
        switch self {
        case .scaleWide: 1.09
        case .scaleSquare: 1.14
        case .selectedWash: 0.18
        case .disabledOpacity: 0.35
        }
    }
}

/// The `motion` group, seconds.
public enum MotionToken: String, CaseIterable, Sendable {
    case readingPillVisible, toastVisible, pageMenuMemory, hintVisible

    public var designName: String { BrowserCore.designName(rawValue) }

    public var value: Double {
        switch self {
        case .readingPillVisible: 4
        case .toastVisible: 2.5
        case .pageMenuMemory: 300
        case .hintVisible: 6
        }
    }
}

/// The `pointer` group, points: the page pointer's disc and ring, Link mode's ring and the scroll
/// anchor. Their drawing is unchanged (DESIGN.md, Smart focus and the pointer); these are the numbers
/// it had in code.
public enum PointerToken: String, CaseIterable, Sendable {
    case discSize, ringSize, borderWidth, grabIconSize
    case linkRingWidth, linkRingPadding, linkRingRadius, linkRingOutlineWidth, linkRingInnerWidth
    case scrollAnchorSize

    public var designName: String { BrowserCore.designName(rawValue) }

    public var value: Double {
        switch self {
        case .discSize: 34
        case .ringSize: 68
        case .borderWidth: 3
        case .grabIconSize: 16
        case .linkRingWidth: 6
        case .linkRingPadding: 6
        case .linkRingRadius: 12
        case .linkRingOutlineWidth: 1.5
        case .linkRingInnerWidth: 2
        case .scrollAnchorSize: 34
        }
    }
}
