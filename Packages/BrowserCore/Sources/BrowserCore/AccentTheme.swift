//
//  AccentTheme.swift
//  BrowserCore
//
//  The accent colours the user can pick in Settings. The colour values are those of Nebula's
//  ten accent themes (alan-maldonado/appletv-nebula-browser at 0185dba, seen in Settings and in
//  _Project/Browser/BrowserPreferencesStore.m); no code of it is used. Six came first;
//  Classic, Crimson, Sky and Gold followed (docs/research/2026-11-07-nebula-settings.md,
//  item 6). Light accents (Classic, Gold, Sky) would hide white labels drawn on them, so a
//  label on the accent is black where white does not reach 3:1 (`labelIsDark`). The values are
//  DESIGN.md's `accent-*` colours: the Dark ones are those ten, the Light ones darker (`DesignTokens`).
//

import Foundation

/// The raw values are stored in settings, so they must never change.
public enum AccentTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case ocean, nebula, emerald, sunset, rose, lavender, classic, crimson, sky, gold

    /// Ocean is the blue the browser has always used, so nobody's browser changes colour by itself.
    public static let `default` = AccentTheme.ocean

    /// The stored theme, or the default when nothing (or something unknown) is stored.
    public init(stored: String?) {
        self = stored.flatMap(AccentTheme.init(rawValue:)) ?? .default
    }

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .ocean: return "Ocean"
        case .nebula: return "Nebula"
        case .emerald: return "Emerald"
        case .sunset: return "Sunset"
        case .rose: return "Rose"
        case .lavender: return "Lavender"
        case .classic: return "Classic"
        case .crimson: return "Crimson"
        case .sky: return "Sky"
        case .gold: return "Gold"
        }
    }

    /// The accent's colours in DESIGN.md: a Light value dark enough to read on the Light backdrop
    /// and the Dark one (the ten colours the app has always had, as 8-bit hex).
    public var token: ColorToken {
        switch self {
        case .ocean: .accentOcean
        case .nebula: .accentNebula
        case .emerald: .accentEmerald
        case .sunset: .accentSunset
        case .rose: .accentRose
        case .lavender: .accentLavender
        case .classic: .accentClassic
        case .crimson: .accentCrimson
        case .sky: .accentSky
        case .gold: .accentGold
        }
    }

    /// The colour in the given appearance. The app is Dark only until stage 7.
    public func color(in appearance: DesignAppearance) -> DesignColor { token.pair[appearance] }

    /// sRGB components, 0...1, of the Dark value (the one the app draws).
    public var rgb: (red: Double, green: Double, blue: Double) { color(in: .dark).components }

    /// Whether a label drawn on the accent (a switch that is on, the pointer's grab icon) is
    /// black: white stays wherever it reaches a 3:1 contrast (WCAG's minimum for large text and
    /// controls), so the darker accents keep their white labels. The Light values are judged the
    /// same way (Classic is black in Light, so its label is white there).
    public func labelIsDark(in appearance: DesignAppearance = .dark) -> Bool {
        Self.contrast(color(in: appearance).luminance, 1) < 3
    }

    /// `labelIsDark` for the Dark value, the one the app draws.
    public var labelIsDark: Bool { labelIsDark(in: .dark) }

    /// The contrast between the accent and the label it gets, 1 to 21.
    public var labelContrast: Double { labelContrast(in: .dark) }

    public func labelContrast(in appearance: DesignAppearance) -> Double {
        Self.contrast(color(in: appearance).luminance, labelIsDark(in: appearance) ? 0 : 1)
    }

    static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
}
