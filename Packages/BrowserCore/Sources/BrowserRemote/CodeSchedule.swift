//
//  CodeSchedule.swift
//  BrowserRemote
//
//  When the pairing code changes on its own (docs/remote.md, The one-time code). Besides the
//  enrolment that uses it up, and Remove and Forget All Phones, the code changes:
//
//  - every `rotation` while the Phone Remote screen shows it, counted from when the code first
//    appeared there, so a photo of an idle screen stops working (owner, 2026-11-08). The code it
//    replaces stays valid for `rotationGrace` more, for a camera that was reading it
//    (`RemoteKeys.rotate`). The screen shows no countdown: the QR code just changes;
//  - `closedGrace` after the screen closes, unless it opens again first.
//
//  Times are seconds on one monotonic clock that the caller passes in (the app passes
//  `ProcessInfo.systemUptime`), so the schedule is tested without waiting. A test launch shortens
//  all three by its time scale (`-WBTestTimeScale`, docs/testing.md); the constants stay the
//  production values.
//

import Foundation

public struct CodeSchedule: Sendable, Equatable {
    /// How long a code stays on screen before the TV makes a new one.
    public static let rotation: Double = 60
    /// How long the code a rotation replaced still pairs a phone.
    public static let rotationGrace: Double = 15
    /// How long a code stays valid after the Phone Remote screen closes.
    public static let closedGrace: Double = 120

    public enum Action: Sendable, Equatable {
        /// On screen for `rotation`: make a new code and keep the old one for `rotationGrace`.
        case rotate
        /// Off screen for `closedGrace`: make a new code; the old one stops at once.
        case expire
    }

    /// When the code on screen is replaced; nil while the code has not been shown.
    public private(set) var deadline: Double?
    /// When the screen closed, while it is closed and the code not yet replaced.
    private var hiddenAt: Double?
    public private(set) var isShown = false
    /// What each length is multiplied by: 1, or a test launch's time scale.
    public let scale: Double

    /// `scale` is 1 outside tests (`TestTimeScale`).
    public init(scale: Double = 1) {
        self.scale = scale
    }

    /// How long the code a rotation replaced still pairs a phone, at this schedule's scale.
    public var grace: Double { Self.rotationGrace * scale }

    /// The Phone Remote screen shows the code. A code shown for the first time gets its deadline;
    /// one shown again keeps the deadline it had.
    public mutating func show(at now: Double) {
        isShown = true
        hiddenAt = nil
        if deadline == nil { deadline = now + Self.rotation * scale }
    }

    /// The Phone Remote screen closed.
    public mutating func hide(at now: Double) {
        isShown = false
        hiddenAt = now
    }

    /// A new code replaced the old one, for any reason: it gets a full `rotation` if the screen
    /// shows it, else none until it is shown, and a closed screen no longer counts down.
    public mutating func newCode(at now: Double) {
        deadline = isShown ? now + Self.rotation * scale : nil
        hiddenAt = nil
    }

    /// What is due at `now`, if anything. After acting, the caller makes the new code and calls
    /// `newCode(at:)`.
    public func due(at now: Double) -> Action? {
        if isShown, let deadline, now >= deadline { return .rotate }
        if !isShown, let hiddenAt, now >= hiddenAt + Self.closedGrace * scale { return .expire }
        return nil
    }
}
