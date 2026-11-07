//
//  PlaybackSpeed.swift
//  BrowserCore
//
//  The speeds the native player offers in AVKit's own speed menu, and how the speed travels
//  between the page's video and the player.
//

import Foundation

public enum PlaybackSpeed {
    /// The rates in the player's speed menu, slowest first.
    public static let rates: [Float] = [0.5, 1, 1.25, 1.5, 2]

    /// The rate the player starts at for a page video playing at `pageRate`: the same rate when
    /// the menu offers it, else normal speed. A page already at 1.5x stays at 1.5x full screen.
    public static func startRate(pageRate: Double) -> Float {
        rates.first { abs(Double($0) - pageRate) < 0.001 } ?? 1
    }

    /// The rate to give the page's video when the player closes, or nil to leave the page's own.
    /// The speed is carried back only when the user changed it in the player: the next press of
    /// play in the page then goes on at the speed they chose, and the page's own speed control
    /// (which follows `playbackRate`) shows it. A speed the user did not touch leaves the page's
    /// rate alone, so a page at a rate the menu does not offer (1.75x, say) keeps it.
    public static func handbackRate(selected: Float?, started: Float) -> Double? {
        guard let selected, selected.isFinite, selected > 0, selected != started else { return nil }
        return Double(selected)
    }

    /// The menu name of `rate` in `locale`: "1.25×", or "1,25×" in Turkish.
    public static func name(of rate: Float, locale: Locale = .current) -> String {
        Double(rate).formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + "×"
    }
}
