//
//  ProfilePattern.swift
//  BrowserCore
//
//  A direction pattern as a profile's lock, instead of the four-digit PIN (docs/design/profiles.md,
//  The pattern; owner, 2026-11-15). 4, 5 or 6 steps of Up, Down, Left and Right, chosen when it is
//  set, 4 by default. A click on the clickpad's ring and a swipe on its touch surface are one step
//  each, however long the swipe. The screen shows only dots, never the directions. The Keychain
//  keeps it as it keeps a PIN (`PINRecord`, kind `pattern`): a salted PBKDF2 hash of the steps
//  written as letters (`UDLR`), with the same count of wrong tries and the same waits.
//

import Foundation

/// What locks a profile.
public enum LockKind: String, Codable, Sendable, CaseIterable {
    case pin
    case pattern

    /// Whether `secret` is one this kind can be: four ASCII digits, or 4 to 6 steps.
    public func isValid(_ secret: String) -> Bool {
        switch self {
        case .pin: PINVerifier.isValid(secret)
        case .pattern: PatternLock.isValid(secret)
        }
    }
}

/// One step of a pattern, written as one letter.
public enum PatternStep: String, Codable, Sendable, CaseIterable {
    case up = "U"
    case down = "D"
    case left = "L"
    case right = "R"
}

public enum PatternLock {
    /// The lengths a pattern may have (owner, 2026-11-15: 6 steps alone was too many).
    public static let lengths = 4...6
    /// The owner's pick.
    public static let defaultLength = 4

    /// 4 to 6 of the letters U, D, L and R, nothing else.
    public static func isValid(_ secret: String) -> Bool {
        lengths.contains(secret.utf8.count) && secret.allSatisfy { PatternStep(rawValue: String($0)) != nil }
    }

    /// How many patterns of `length` steps there are: 4 to the power of the length.
    public static func count(length: Int) -> Int { 1 << (2 * length) }

    /// Seconds of non-stop guessing, with `PINBackoff`'s waits, before `tries` tries are made: the
    /// waits after the first `tries - 1` wrong ones. Typing time is left out.
    public static func guessingTime(tries: Int) -> TimeInterval {
        guard tries > 1 else { return 0 }
        return (1..<tries).reduce(0) { $0 + PINBackoff.wait(after: $1) }
    }
}

/// The pattern pad's input on the TV: arrow clicks on the clickpad's ring, swipes on its touch
/// surface, Back and Play/Pause, turned into what the pad does. One swipe is one step however long
/// it is. A thumb that clicks the ring also moves on the surface, so a swipe that ends within
/// `swipeGuard` of a click is that click again and adds nothing.
public struct PatternInput: Sendable {
    public enum Event: Sendable, Equatable {
        /// An arrow click on the ring (or a keyboard's arrow key).
        case click(PatternStep)
        /// A swipe that ended, with how far it travelled, points.
        case swipe(dx: Double, dy: Double)
        /// Back (the Siri Remote's Back or Menu button).
        case back
        /// Play/Pause.
        case playPause
    }

    public enum Effect: Sendable, Equatable {
        case step(PatternStep)
        case removeLast
        case cancel
        case none
    }

    /// Seconds after an arrow click in which a swipe is the same thumb, not a step.
    public static let swipeGuard: TimeInterval = 0.3
    /// A swipe shorter than this is a resting or slipping thumb, points. The touch surface reports
    /// about 1,900 points across, so this is about a twelfth of it.
    public static let minimumSwipe: Double = 150
    /// The longer axis must be at least this many times the shorter, or the swipe is diagonal and
    /// says no direction.
    public static let axisRatio: Double = 1.5

    private var lastClick: TimeInterval?

    public init() {}

    /// What `event` at `time` (seconds on one clock) does, with `entered` steps typed so far.
    public mutating func handle(_ event: Event, at time: TimeInterval, entered: Int) -> Effect {
        switch event {
        case .click(let step):
            lastClick = time
            return .step(step)
        case .swipe(let dx, let dy):
            if let lastClick, time - lastClick < Self.swipeGuard, time >= lastClick { return .none }
            return Self.direction(dx: dx, dy: dy).map(Effect.step) ?? .none
        case .back:
            // Back takes a step off; with none typed it leaves the pad, as Menu does on the PIN pad.
            return entered > 0 ? .removeLast : .cancel
        case .playPause:
            return entered > 0 ? .removeLast : .none
        }
    }

    /// The direction of a swipe that travelled `dx`, `dy` (y grows downwards), or nil when it is
    /// too short or diagonal.
    public static func direction(dx: Double, dy: Double) -> PatternStep? {
        guard dx.isFinite, dy.isFinite else { return nil }
        let across = abs(dx)
        let down = abs(dy)
        guard max(across, down) >= minimumSwipe else { return nil }
        if across >= down * axisRatio { return dx > 0 ? .right : .left }
        if down >= across * axisRatio { return dy > 0 ? .down : .up }
        return nil
    }
}
