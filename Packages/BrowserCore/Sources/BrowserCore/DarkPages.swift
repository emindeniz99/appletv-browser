//
//  DarkPages.swift
//  BrowserCore
//
//  Dark Pages in Settings and per site: Off, On, or Automatic (owner, 2026-11-15), which darkens
//  pages while the app is drawn Dark and leaves them as they are while it is Light. The app follows
//  the Apple TV's Appearance (Settings > General > Appearance), whose own Automatic is Light by day
//  and Dark at night, so a site set to Automatic is dark at night and normal by day.
//

import Foundation

public enum DarkPages: String, Codable, CaseIterable, Sendable {
    case off, on, automatic

    /// Whether a page is darkened while the app is drawn in `appearance`.
    public func isDark(in appearance: DesignAppearance) -> Bool {
        switch self {
        case .off: false
        case .on: true
        case .automatic: appearance == .dark
        }
    }

    /// On or Off, the two values builds before Automatic stored as a switch.
    public init(_ on: Bool) {
        self = on ? .on : .off
    }

    /// Settings' value as the defaults hold it: a choice's name, or the switch older builds wrote
    /// (true and false read as On and Off). Anything else is Off, the default.
    public init(stored: Any?) {
        switch stored {
        case let text as String: self = DarkPages(rawValue: text) ?? .off
        case let number as NSNumber: self = DarkPages(number.boolValue)
        default: self = .off
        }
    }
}
