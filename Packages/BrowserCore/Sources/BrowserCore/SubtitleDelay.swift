//
//  SubtitleDelay.swift
//  BrowserCore
//
//  Moving the page's subtitles earlier or later in the native player (C13; the ±0.5 s step and the
//  ±30 s limit are mrowser's `SubtitleSyncController`, MIT, as an idea only, no code). The
//  browser draws the page's WebVTT cues itself, so the delay only changes the time the cues are
//  looked up at. A delay is remembered per video: in the profile's store for normal tabs, in
//  memory (`Memory`) for private tabs.
//

import Foundation

public enum SubtitleDelay {
    /// One press of Earlier or Later, in seconds.
    public static let step: Double = 0.5
    /// The largest delay either way, in seconds.
    public static let limit: Double = 30
    /// The store and the private memory keep the delays of this many videos, the newest.
    public static let maxEntries = 500

    /// `delay` as the player uses it: a multiple of `step` between `-limit` and `limit`; 0 for a
    /// value that is not a number.
    public static func clamped(_ delay: Double) -> Double {
        guard delay.isFinite else { return 0 }
        let snapped = (delay / step).rounded() * step
        // `-0.0` would read as "-0.0 sec".
        return min(limit, max(-limit, snapped)) + 0
    }

    /// The delay after `steps` presses from `delay`: positive is Later, negative Earlier.
    public static func adjusted(_ delay: Double, bySteps steps: Int) -> Double {
        clamped(clamped(delay) + Double(steps) * step)
    }

    /// The cue time to show at `playbackTime`. A positive delay shows each cue later: at
    /// `playbackTime` the player shows the cue that was due `delay` seconds earlier.
    public static func cueTime(playbackTime: Double, delay: Double) -> Double {
        playbackTime - clamped(delay)
    }

    /// The video a delay belongs to: the same identity as the remembered position
    /// (`PlaybackResume.key`), so a source address with a signed or rotating query, or another
    /// host of the same site, still finds it, and no token in the source's query is kept.
    public static func key(pageURL: URL?, videoURL: URL) -> String? {
        PlaybackResume.key(pageURL: pageURL, videoURL: videoURL)
    }

    /// The delay as the menu shows it in `locale`: "+1.5 sec", "-2.0 sec", "0.0 sec", or
    /// "+1,5 sn." in Turkish.
    public static func name(of delay: Double, locale: Locale = .current) -> String {
        Measurement(value: clamped(delay), unit: UnitDuration.seconds).formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))
            ).locale(locale))
    }

    /// Private tabs' delays, in memory only, ended with the last private tab. Deliberately not
    /// Codable, so nothing in it can be written anywhere.
    public struct Memory: Equatable, Sendable {
        private var delays: [String: Double] = [:]
        /// Keys oldest first, for the cap.
        private var order: [String] = []

        public init() {}

        public var count: Int { delays.count }

        /// The delay for `key`, 0 when none was set.
        public func delay(forKey key: String) -> Double {
            delays[key] ?? 0
        }

        /// Keeps `delay` for `key` as the newest; 0 forgets the video. Past `maxEntries` the
        /// oldest goes.
        public mutating func set(_ delay: Double, forKey key: String) {
            order.removeAll { $0 == key }
            let delay = SubtitleDelay.clamped(delay)
            guard delay != 0 else {
                delays[key] = nil
                return
            }
            delays[key] = delay
            order.append(key)
            while order.count > SubtitleDelay.maxEntries { delays[order.removeFirst()] = nil }
        }
    }
}
