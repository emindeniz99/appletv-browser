//
//  TapToClick.swift
//  BrowserCore
//
//  Settings > Siri Remote > Tap to Click (off by default): a light tap on the clickpad does what
//  a Select press does, on the page and on the other screens (`action(on:)`). Apple's guidelines
//  keep the press for Select because a thumb resting on the remote taps by accident, so only a
//  touch that looks deliberate counts: short, still, with no press while it was down, and not
//  right after other input, on every screen alike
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

    /// Where a tap lands, as the app finds the screen when the touch lifts.
    public enum Screen: Equatable, Sendable {
        /// A web page with nothing over it, focus on its surface (in-page full screen too).
        /// `isMediaPlaying`: the page's own video or audio plays, by its media reports.
        case page(PointerMode, isDragging: Bool, isMediaPlaying: Bool)
        /// A screen of the system's focus engine: the toolbar, the sidebar, the start page, the
        /// error screen, the page menu, Share and other menus, alerts, Settings and the other
        /// panels, All Tabs, the profile picker and the PIN pad.
        case focused
        /// The pattern pad: each step is a direction, and a tap has none.
        case patternPad
        /// AVKit's player, which reads the touch surface itself.
        case nativePlayer
        /// The system keyboard, on the search screen or a page field's prompt.
        case keyboard
    }

    /// What a tap does.
    public enum Action: Equatable, Sendable {
        /// What a Select press does on the page: a click at the pointer, or the highlighted
        /// element in smart focus (the highlight shown again when none is on screen).
        case pageSelect
        /// Activates the focused control, as a Select press does there.
        case activateFocused
        case nothing
    }

    /// What a tap on `screen` does (owner, 2026-11-15). On a page, Pointer and smart focus take
    /// it; Click Only does not, the surface being for presses alone, nor Drag mode, where Select
    /// drops what is held; and nothing does while the page's media plays, so a resting thumb
    /// cannot pause the film (a press still can). Every focus-engine screen takes it, the PIN pad
    /// included. The pattern pad, AVKit's player and the keyboard take none: a pattern is entered
    /// with clicks and swipes, AVKit answers the touch itself, and a stray tap would type a key.
    public static func action(on screen: Screen) -> Action {
        switch screen {
        case .page(let mode, let isDragging, let isMediaPlaying):
            guard !isDragging, !isMediaPlaying else { return .nothing }
            switch mode {
            // In Keyboard mode a tap is Enter, as Select is.
            case .pointer, .smartFocus, .keys: return .pageSelect
            case .clicksOnly: return .nothing
            }
        case .focused: return .activateFocused
        case .patternPad, .nativePlayer, .keyboard: return .nothing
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
