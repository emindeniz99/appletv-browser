//
//  AccentTheme.swift
//  BrowserCore
//
//  The accent colours the user can pick in Settings. The colours are Nebula's accent themes
//  from nebula-browser (alan-maldonado/appletv-nebula-browser, at 30809e0):
//  _Project/Browser/BrowserPreferencesStore.m, BrowserThemeColorAtIndex(). The first six came
//  in first; Classic, Crimson, Sky and Gold followed (Nebula at 0185dba, the same file, lines
//  36-61; docs/research/2026-11-07-nebula-settings.md, item 6). Light accents (Classic, Gold,
//  Sky) would hide white labels drawn on them, so a label on the accent is black where white
//  does not reach 3:1 (`labelIsDark`).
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

    /// sRGB components, 0...1.
    public var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .ocean: return (0.04, 0.52, 1.00)
        case .nebula: return (0.48, 0.42, 0.87)
        case .emerald: return (0.19, 0.82, 0.35)
        case .sunset: return (1.00, 0.62, 0.04)
        case .rose: return (1.00, 0.18, 0.57)
        case .lavender: return (0.75, 0.35, 0.95)
        case .classic: return (1.00, 1.00, 1.00)
        // #FF453A, #64D2FF and #FFD60A.
        case .crimson: return (1.00, 0.27, 0.23)
        case .sky: return (0.39, 0.82, 1.00)
        case .gold: return (1.00, 0.84, 0.04)
        }
    }

    /// Whether a label drawn on the accent (a switch that is on, the pointer's grab icon) is
    /// black: white stays wherever it reaches a 3:1 contrast (WCAG's minimum for large text and
    /// controls), so the darker accents keep their white labels.
    public var labelIsDark: Bool { Self.contrast(Self.luminance(rgb), 1) < 3 }

    /// The contrast between the accent and the label it gets, 1 to 21.
    public var labelContrast: Double { Self.contrast(Self.luminance(rgb), labelIsDark ? 0 : 1) }

    /// WCAG 2's relative luminance of an sRGB colour.
    static func luminance(_ rgb: (red: Double, green: Double, blue: Double)) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue)
    }

    static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
}
