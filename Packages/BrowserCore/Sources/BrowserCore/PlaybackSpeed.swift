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

/// Select held in the full-screen player plays at double speed until it is let go, then the rate
/// from before the hold comes back (the owner's pick from sofa-tv-browser's player, `2cf52ae`,
/// `efa6da8`; GPL-3.0, the idea only). Only a video that plays: on a paused one the hold is left to
/// the player, whose Select plays it.
public struct HeldDoubleSpeed: Equatable, Sendable {
    /// The rate while Select is held.
    public static let rate: Float = 2
    /// How long Select must stay down: the browser's own held Select (0.55 s) is a little longer,
    /// and the player has no other use for a held Select.
    public static let minimumPressDuration: TimeInterval = 0.5

    /// The rate before the hold, while Select is held.
    public private(set) var previousRate: Float?

    public var isHeld: Bool { previousRate != nil }

    public init() {}

    /// Select was held at `rate`: the rate to play at, or nil when the hold does nothing (paused,
    /// an item that cannot play fast, or a hold already on).
    public mutating func began(rate: Float, canPlayFast: Bool) -> Float? {
        guard previousRate == nil, canPlayFast, rate.isFinite, rate > 0 else { return nil }
        previousRate = rate
        return Self.rate
    }

    /// Select was let go, or the hold was cancelled: the rate to go back to, or nil when no hold
    /// was on.
    public mutating func ended() -> Float? {
        defer { previousRate = nil }
        return previousRate
    }
}
