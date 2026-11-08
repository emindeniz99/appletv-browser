//
//  AccentTheme.swift
//  BrowserCore
//
//  The accent colours the user can pick in Settings. The colour values are those of Nebula's
//  accent themes (alan-maldonado/appletv-nebula-browser at 0185dba, seen in Settings and in
//  _Project/Browser/BrowserPreferencesStore.m); no code of it is used. We keep six of its ten
//  and leave out Classic (white, which disappears on a focused white button) and the colours
//  closest to the ones kept.
//

import Foundation

/// The raw values are stored in settings, so they must never change.
public enum AccentTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case ocean, nebula, emerald, sunset, rose, lavender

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
        }
    }
}
