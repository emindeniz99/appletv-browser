import Testing

@testable import BrowserCore

/// Tap to Click lets a light tap on the clickpad do what Select does. Apple keeps the press for
/// Select because a thumb that rests on the remote, picks it up or comes back down after a swipe
/// taps by accident, and an accidental Select opens a link. So every way a touch can look like a
/// tap without being one must be turned away, while a plain tap still clicks.
@Suite struct TapToClickTests {
    /// One touch: down at `start`, moved `travel` points in steps of at most 2, up `duration` later.
    private func touch(
        _ rule: inout TapToClick, at start: Double, for duration: Double = 0.1, travel: Double = 0
    ) -> TapToClick.Verdict {
        rule.touchBegan(at: start)
        var left = travel
        while left > 0 {
            let step = min(2, left)
            rule.touchMoved(dx: step, dy: 0)
            left -= step
        }
        return rule.touchEnded(at: start + duration)
    }

    @Test("A short, still touch with nothing before it is a tap")
    func plainTap() {
        var rule = TapToClick()
        #expect(touch(&rule, at: 10, for: 0.09, travel: 2) == .tap)
    }

    @Test("A touch held past 180 ms is a resting thumb, not a tap")
    func rest() {
        var rule = TapToClick()
        #expect(touch(&rule, at: 10, for: 0.18) == .tap, "libinput's tap timeout still counts")
        #expect(touch(&rule, at: 20, for: 0.19) == .tooLong)
        #expect(touch(&rule, at: 30, for: 2) == .tooLong, "a thumb parked on the clickpad")
    }

    @Test("A touch that travels past the dead zone is a swipe, however short")
    func moved() {
        var rule = TapToClick()
        #expect(touch(&rule, at: 10, travel: TapToClick.maxTravel) == .tap)
        #expect(touch(&rule, at: 20, travel: TapToClick.maxTravel + 1) == .moved)
        rule.touchBegan(at: 30)
        rule.touchMoved(dx: -6, dy: 0)
        rule.touchMoved(dx: 6, dy: 0)
        #expect(rule.touchEnded(at: 30.1) == .moved, "travel counts both ways: a wiggle is not still")
    }

    /// The pointer and the tap read the same touch steps: had the tap's limit been looser than the
    /// dead zone, one touch could move the pointer off its target and then click where it landed.
    @Test("A touch that moved the pointer never clicks")
    func pointerMoveNeverClicks() {
        var taps = 0
        for steps in [[3.0, 3, 3], [9], [4, 4, 0.5], [1, 1, 1, 1, 1, 1, 1, 1, 1], [2, 2, 2, 2], [1, 3]] {
            var rule = TapToClick()
            var pointer = TouchPointer()
            pointer.begin()
            rule.touchBegan(at: 10)
            for step in steps {
                rule.touchMoved(dx: step, dy: 0)
                _ = pointer.move(dx: step, dy: 0, dt: 0.01, multiplier: 1)
            }
            // TouchPointer leaves the dead zone with a zero move; one more step shows whether it did.
            let live = pointer.move(dx: 1, dy: 0, dt: 0.01, multiplier: 1) != .zero
            let verdict = rule.touchEnded(at: 10.1)
            #expect(!(live && verdict == .tap), "steps \(steps)")
            if verdict == .tap { taps += 1 }
        }
        #expect(taps == 2, "a touch that stayed inside the dead zone still taps")
    }

    /// In smart focus a swipe moves the highlight once per 260 points, and the highlight is always
    /// on something that clicks: a swipe that moved it must never also activate where it went.
    @Test("Smart focus: a swipe that moved the highlight never activates it")
    func linkSwipeNeverActivates() {
        var rule = TapToClick()
        var swipe = LinkSwipe()
        swipe.begin()
        rule.touchBegan(at: 10)
        var moves = 0
        for _ in 0..<14 {
            rule.touchMoved(dx: 20, dy: 0)
            if swipe.move(dx: 20, dy: 0) != nil { moves += 1 }
        }
        #expect(moves == 1)
        #expect(rule.touchEnded(at: 10.15) == .moved)
    }

    /// The case that matters most in smart focus: the swipe lands the highlight on a link, the
    /// thumb comes straight back down, and a tap there would open the link.
    @Test("Smart focus: the thumb coming back down right after a swipe does not activate")
    func thumbAfterLinkSwipe() {
        var rule = TapToClick()
        #expect(touch(&rule, at: 10, for: 0.25, travel: LinkSwipe.step) == .moved)
        #expect(touch(&rule, at: 10.25 + 0.15, for: 0.05) == .tooSoon)
    }

    @Test("A thumb that comes back down right after a swipe is not a tap; a pause later is")
    func quietAfterTouch() {
        var rule = TapToClick()
        #expect(touch(&rule, at: 10, for: 0.3, travel: 200) == .moved)
        #expect(touch(&rule, at: 10.3 + 0.2, for: 0.05) == .tooSoon)
        // The rejected touch starts its own quiet time, so the next tap waits after it too.
        #expect(touch(&rule, at: 10.55 + 0.31, for: 0.05) == .tap)
    }

    @Test("A quick second tap is too soon, so a double tap clicks once")
    func doubleTap() {
        var rule = TapToClick()
        #expect(touch(&rule, at: 10, for: 0.08) == .tap)
        #expect(touch(&rule, at: 10.2, for: 0.08) == .tooSoon)
    }

    @Test("The thumb settling after an arrow press is not a tap")
    func quietAfterArrow() {
        var rule = TapToClick()
        rule.pressBegan(at: 10)
        rule.pressEnded(at: 10.1)
        #expect(touch(&rule, at: 10.1 + 0.4, for: 0.05) == .tooSoon)
        #expect(touch(&rule, at: 10.1 + 0.4 + 0.05 + TapToClick.quietAfterTouch + 0.01, for: 0.05) == .tap)
    }

    @Test("A click on the clickpad is the Select; the touch under it adds no second click")
    func clickIsNotAlsoATap() {
        var rule = TapToClick()
        rule.touchBegan(at: 10)
        rule.pressBegan(at: 10.03)
        rule.pressEnded(at: 10.08)
        #expect(rule.touchEnded(at: 10.1) == .pressed)
    }

    @Test("A press whose release reaches the app during the touch still counts as pressed")
    func pressEndsDuringTouch() {
        var rule = TapToClick()
        rule.pressBegan(at: 9.0)
        rule.touchBegan(at: 10)
        rule.pressEnded(at: 10.05)
        #expect(rule.touchEnded(at: 10.1) == .pressed)
    }

    @Test("A tap while a press is held does nothing extra")
    func tapDuringHeldPress() {
        var rule = TapToClick()
        rule.pressBegan(at: 10)
        #expect(touch(&rule, at: 11.5, for: 0.05) == .pressed, "Select held 1.5 s: past the quiet time")
    }

    @Test("A lost release does not end taps for good")
    func lostRelease() {
        var rule = TapToClick()
        rule.pressBegan(at: 10)
        #expect(touch(&rule, at: 10 + TapToClick.lostReleaseAfter + 0.1, for: 0.05) == .tap)
        rule.pressBegan(at: 20)
        rule.pressEnded(at: 20.1)
        #expect(
            touch(&rule, at: 21, for: 0.05) == .tap, "the stale press does not stay counted after the next one ends")
    }

    @Test("A touch the system cancels never clicks, and starts the quiet time")
    func cancelled() {
        var rule = TapToClick()
        rule.touchBegan(at: 10)
        rule.touchCancelled(at: 10.05)
        #expect(rule.touchEnded(at: 10.06) == .none)
        #expect(touch(&rule, at: 10.2, for: 0.05) == .tooSoon)
    }

    private func onPage(_ mode: SitePointerMode, dragging: Bool = false, mediaPlaying: Bool = false)
        -> TapToClick.Action
    {
        TapToClick.action(on: .page(mode, isDragging: dragging, isMediaPlaying: mediaPlaying))
    }

    @Test("On a page, taps act in Pointer and smart focus, never in Click Only or while dragging")
    func modes() {
        #expect(onPage(.pointer) == .pageSelect)
        #expect(onPage(.smartFocus) == .pageSelect)
        #expect(onPage(.clicksOnly) == .nothing, "Click Only keeps the surface for presses")
        #expect(onPage(.pointer, dragging: true) == .nothing, "in Drag mode Select drops the grab")
    }

    /// A thumb resting on the clickpad during a film taps by accident, and a tap on the page clicks
    /// the video (often a pause). So while the page's own media plays no tap clicks, with the
    /// pointer or in smart focus; once it is paused, taps click again (owner, 2026-11-15).
    @Test("No tap clicks the page while its media plays; paused media takes taps again")
    func playingMedia() {
        for mode in [SitePointerMode.pointer, .smartFocus] {
            #expect(onPage(mode, mediaPlaying: true) == .nothing, "\(mode) over playing media")
            #expect(onPage(mode, mediaPlaying: false) == .pageSelect, "\(mode) over paused media")
        }
    }

    /// The owner asked for taps beyond the page (2026-11-15): every focus-engine screen, the PIN
    /// pad among them, activates its focused control, as a press would.
    @Test("Every focus-engine screen takes a tap on its focused control")
    func focusedScreens() {
        #expect(TapToClick.action(on: .focused) == .activateFocused)
    }

    /// Where a tap would mean nothing, or something nobody meant: a pattern step is a direction and
    /// a tap has none; AVKit reads the touch surface itself; a stray tap on the keyboard types.
    @Test("The pattern pad, the native player and the keyboard take no tap")
    func screensWithoutTaps() {
        #expect(TapToClick.action(on: .patternPad) == .nothing)
        #expect(TapToClick.action(on: .nativePlayer) == .nothing)
        #expect(TapToClick.action(on: .keyboard) == .nothing)
    }
}
