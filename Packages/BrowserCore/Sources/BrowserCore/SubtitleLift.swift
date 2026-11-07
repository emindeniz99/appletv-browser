//
//  SubtitleLift.swift
//  BrowserCore
//
//  When the native player's subtitle line moves up out of the way of AVKit's controls.
//

/// The subtitle line sits low over the picture and moves up while AVKit's controls show. AVKit
/// reports its full transport bar through a delegate callback, but not the short progress bar
/// (scrubber and times, no title) it shows for a few seconds after a jump in the video, such as
/// playing a finished video again from its start: the line then sat over the time labels. So a
/// jump in the playback time, one that playback at the current rate does not explain, lifts the
/// line for `jumpLiftDuration` seconds as well.
public struct SubtitleLift: Sendable {
    /// Seconds of media time beyond what playback explains that count as a jump.
    public static let jumpThreshold: Double = 1.5
    /// How long a jump keeps the line lifted, in seconds: about as long as AVKit's short
    /// progress bar stays.
    public static let jumpLiftDuration: Double = 5

    private var last: (media: Double, wall: Double, rate: Double)?
    private var liftedUntil: Double?

    public init() {}

    /// Records the playback time `media` at clock time `wall` (both seconds), playing at `rate`.
    /// Returns true when the time jumped since the last sample: the line is then lifted until
    /// `wall + jumpLiftDuration`.
    @discardableResult
    public mutating func observe(media: Double, wall: Double, rate: Double) -> Bool {
        defer { last = (media, wall, rate) }
        guard media.isFinite, let last, last.media.isFinite else { return false }
        let expected = (wall - last.wall) * last.rate
        guard abs((media - last.media) - expected) > Self.jumpThreshold else { return false }
        liftedUntil = wall + Self.jumpLiftDuration
        return true
    }

    /// Whether the line should be up at clock time `wall`: while the transport bar shows, and
    /// for a while after a jump.
    public func isLifted(at wall: Double, transportBarVisible: Bool) -> Bool {
        transportBarVisible || (liftedUntil.map { wall < $0 } ?? false)
    }

    /// When a jump's lift ends, if one is pending at `wall`.
    public func liftEnds(after wall: Double) -> Double? {
        liftedUntil.flatMap { $0 > wall ? $0 : nil }
    }
}
