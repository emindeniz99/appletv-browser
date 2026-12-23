import Testing

@testable import BrowserCore

/// What the native player says over the picture, and whose notice the end of the video waits for. The
/// end at 0.01 times the speed takes a minute and a half to pass, so a wait nobody ends is a film that
/// stands still.
@Suite struct PlayerNoticesTests {
    // docs/bugs/2026-12-23-film-stands-still-before-its-end.md: the line about a film's subtitles held the
    // end, with no notice whose end would let it go.
    @Test("A line never holds the end, while it shows or after it")
    func lineHoldsNothing() {
        var notices = PlayerNotices()
        notices.show(line: "No subtitles", at: 100)
        for now in [100.0, 104, 107.9, 108, 5000] {
            let holds = notices.holdEnd(time: 29.5, duration: 30, rate: 1, at: now)
            #expect(!holds, "held at \(now)")
        }
        #expect(!notices.isHoldingEnd)
    }

    @Test("Undo Skip holds the end once, and the video plays on at its speed when the notice goes")
    func undoHoldsTheEnd() {
        var notices = PlayerNotices()
        notices.offerUndo("Skipped: Sponsor", at: 100)
        let early = notices.holdEnd(time: 28.9, duration: 30, rate: 1.5, at: 100)
        let held = notices.holdEnd(time: 29, duration: 30, rate: 1.5, at: 101)
        let again = notices.holdEnd(time: 29.01, duration: 30, rate: PlayerNotices.holdRate, at: 102)
        #expect([early, held, again] == [false, true, false])
        #expect(notices.releaseEnd(at: 107.9) == nil)
        #expect(notices.releaseEnd(at: 108) == 1.5)
        #expect(notices.releaseEnd(at: 109) == nil, "it plays on once")
        // Until its end it is not held a second time.
        let later = notices.holdEnd(time: 29.2, duration: 30, rate: 1.5, at: 107)
        #expect(!later)
    }

    @Test("Undo Skip chosen, or the video moved back, ends the wait at once")
    func viewerEndsTheWait() {
        var chosen = PlayerNotices()
        chosen.offerUndo("Skipped: Sponsor", at: 0)
        #expect(chosen.holdEnd(time: 29, duration: 30, rate: 1, at: 0))
        chosen.undone()
        #expect(chosen.badge(at: 1) == nil)
        #expect(chosen.releaseEnd(at: 1) == 1)

        var moved = PlayerNotices()
        moved.offerUndo("Skipped: Sponsor", at: 0)
        #expect(moved.holdEnd(time: 29, duration: 30, rate: 1, at: 0))
        #expect(moved.releaseEnd(movedBack: true, at: 1) == 1)
    }

    /// Whatever keeps a notice up, a held end plays on: here a new skip renews it again and again.
    @Test("No wait is longer than the bound")
    func bound() {
        var notices = PlayerNotices()
        notices.offerUndo("Skipped: Sponsor", at: 0)
        #expect(notices.holdEnd(time: 29, duration: 30, rate: 1, at: 0))
        for now in stride(from: 1.0, to: PlayerNotices.longestHold, by: 1) {
            notices.offerUndo("Skipped: Sponsor", at: now)
            #expect(notices.releaseEnd(at: now) == nil)
        }
        #expect(notices.offersUndo(at: PlayerNotices.longestHold))
        #expect(notices.releaseEnd(at: PlayerNotices.longestHold) == 1)
        #expect(PlayerNotices.longestHold > PlayerNotices.shown, "the notice ends an ordinary wait")
    }

    /// The two share one place on screen: neither takes the other's time or text with it.
    @Test("A line and Undo Skip each keep their own time")
    func apart() {
        var notices = PlayerNotices()
        notices.offerUndo("Skipped: Sponsor", at: 0)
        #expect(notices.holdEnd(time: 29, duration: 30, rate: 1, at: 0))
        notices.show(line: "No subtitles", at: 3)
        #expect(notices.badge(at: 4) == "Skipped: Sponsor")
        #expect(notices.nextChange(after: 4) == 8)
        #expect(notices.badge(at: 8) == "No subtitles")
        #expect(notices.releaseEnd(at: 8) == 1, "the line does not hold what Undo Skip held")
        #expect(notices.nextChange(after: 8) == 11)
        #expect(notices.badge(at: 11) == nil)
        #expect(notices.nextChange(after: 11) == nil)
    }
}
