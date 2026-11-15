//
//  TapToClick.swift
//  BrowserCore
//
//  Settings > Siri Remote > Tap to Click (off by default): a light tap on the clickpad does what
//  a Select press does. Apple's guidelines keep the press for Select because a thumb resting on
//  the remote taps by accident, so only a touch that looks deliberate counts: short, still, with
//  no press while it was down, and not right after other input
//  (docs/research/2026-11-15-pin-entry-and-clickpad-touch.md, part B).
//
//  The limits follow Linux's touchpad driver, libinput 1.31 (`evdev-mt-touchpad-tap.c` and
//  `evdev-mt-touchpad.c`): a tap ends within 180 ms, and the touchpad ignores touches for 300 ms
//  after the TrackPoint moved and for 500 ms after typing. libinput's own measurement of 6,800
//  taps from ten people put 95% of them under 116 ms (who-t.blogspot.com, "libinput touchpad tap
//  analysis", 2016). Only numbers were taken, no code.
//

import Foundation

public struct TapToClick: Sendable {
    /// The longest touch that is a tap, in seconds: libinput's tap timeout. Its measured taps were
    /// 95% under 116 ms; a thumb that lands and rests stays down much longer.
    public static let maxDuration: Double = 0.18
    /// The most a tap may travel, in touch points: the pointer's dead zone, so a touch that moved
    /// the pointer (or could have) never also clicks.
    public static let maxTravel: Double = TouchPointer.deadZone
    /// No tap begins this soon after another touch lifted: a thumb that comes back down at the end
    /// of a swipe, or brushes the surface again, is not a tap. libinput ignores the touchpad for
    /// 300 ms after the TrackPoint moved.
    public static let quietAfterTouch: Double = 0.3
    /// No tap begins this soon after a press began or ended: the thumb settles on the surface
    /// after pressing an arrow or Select. The time a thumb took to settle after an arrow on the
    /// owner's TV (`ArrowTouchGuard.settleTime`), and libinput's quiet time after typing.
    public static let quietAfterPress: Double = ArrowTouchGuard.settleTime
    /// A press that has sent nothing for this long is taken as released: a release can be lost
    /// (docs/bugs/2026-11-07-pointer-glide.md), and a lost one would end taps for good. Longer
    /// than any hold the browser acts on (Select 0.55 s, Play/Pause 0.6 s).
    public static let lostReleaseAfter: Double = 2

    /// The page modes where a tap does what Select does. Pointer: a click at the pointer. Smart
    /// focus: the highlighted element, or the highlight shown again (owner, 2026-11-15). Not
    /// Click Only, where the surface is for presses alone, and never Drag mode, where Select
    /// drops what is held. Never while the page's own video or audio plays (owner, 2026-11-15):
    /// a thumb resting on the clickpad would pause the film; a press still does what it did.
    public static func acts(in mode: SitePointerMode, isDragging: Bool, isMediaPlaying: Bool) -> Bool {
        guard !isDragging, !isMediaPlaying else { return false }
        switch mode {
        case .pointer, .smartFocus: return true
        case .clicksOnly: return false
        }
    }

    /// What a touch was when it lifted.
    public enum Verdict: Equatable, Sendable {
        /// A tap: it does what Select does.
        case tap
        /// Down longer than `maxDuration`: a rest, not a tap.
        case tooLong
        /// Travelled more than `maxTravel`: a swipe.
        case moved
        /// A press began or ended while it was down, or one was held when it began: the press
        /// itself is the Select, and the tap adds nothing.
        case pressed
        /// It began within the quiet time after another touch or a press.
        case tooSoon
        /// It never began here, or the system took it (`touchCancelled`).
        case none
    }

    private var touchStart: Double?
    private var travel: Double = 0
    private var sawPress = false
    private var beganTooSoon = false
    private var quietUntil = -Double.infinity
    private var pressesDown = 0
    private var lastPressEvent = -Double.infinity

    public init() {}

    /// A finger landed at `time`.
    public mutating func touchBegan(at time: Double) {
        touchStart = time
        travel = 0
        beganTooSoon = time < quietUntil
        sawPress = isPressHeld(at: time)
    }

    /// The finger moved by (`dx`, `dy`) touch points, whatever the move did on screen.
    public mutating func touchMoved(dx: Double, dy: Double) {
        guard touchStart != nil else { return }
        travel += hypot(dx, dy)
    }

    /// The finger lifted at `time`. Only a `.tap` does anything.
    public mutating func touchEnded(at time: Double) -> Verdict {
        guard let start = touchStart else { return .none }
        let verdict: Verdict =
            if sawPress {
                .pressed
            } else if travel > Self.maxTravel {
                .moved
            } else if time - start > Self.maxDuration {
                .tooLong
            } else if beganTooSoon {
                .tooSoon
            } else {
                .tap
            }
        finishTouch(at: time)
        return verdict
    }

    /// The system took the touch at `time` (a screen came up, the remote went away): no tap.
    public mutating func touchCancelled(at time: Double) {
        guard touchStart != nil else { return }
        finishTouch(at: time)
    }

    /// A remote button went down at `time`.
    public mutating func pressBegan(at time: Double) {
        if !isPressHeld(at: time) { pressesDown = 0 }
        pressesDown += 1
        notePress(at: time)
    }

    /// A remote button came up, or its press was cancelled, at `time`.
    public mutating func pressEnded(at time: Double) {
        pressesDown = max(0, pressesDown - 1)
        notePress(at: time)
    }

    private func isPressHeld(at time: Double) -> Bool {
        pressesDown > 0 && time - lastPressEvent < Self.lostReleaseAfter
    }

    private mutating func notePress(at time: Double) {
        lastPressEvent = time
        quietUntil = max(quietUntil, time + Self.quietAfterPress)
        if touchStart != nil { sawPress = true }
    }

    private mutating func finishTouch(at time: Double) {
        touchStart = nil
        travel = 0
        sawPress = false
        beganTooSoon = false
        quietUntil = max(quietUntil, time + Self.quietAfterTouch)
    }
}
