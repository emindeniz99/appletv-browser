import Testing

@testable import BrowserCore

/// A Play/Pause held for 1.19 s raised the toolbar instead of playing the page's video
/// (docs/bugs/2026-11-15-held-play-pause-read-as-tap.md): the hold recognizer decides from a
/// main-thread timer, which a busy first launch let run late, so the hold never began and the tap,
/// which waits for the hold to fail, took the press. The press's own length decides now.
@Suite struct PlayPauseHoldTests {
    @Test("A press as long as the hold's minimum is a hold, whatever the recognizer did")
    func longPressIsAHold() {
        // The failing runs' press, and one exactly at the minimum.
        #expect(PlayPauseHold.isHold(pressLasted: 1.19))
        #expect(PlayPauseHold.isHold(pressLasted: PlayPauseHold.minimumPressDuration))
    }

    @Test("A real tap stays a tap: the toolbar, as before")
    func shortPressIsATap() {
        #expect(!PlayPauseHold.isHold(pressLasted: 0.12))
        #expect(!PlayPauseHold.isHold(pressLasted: PlayPauseHold.minimumPressDuration - 0.01))
    }

    @Test("A press whose start the tap did not see counts as a tap")
    func unknownLengthIsATap() {
        // A press already down when the tap started watching: nothing says it was long.
        #expect(!PlayPauseHold.isHold(pressLasted: nil))
    }

    @Test("The hold's minimum is the 0.6 s the Remote Controls docs give")
    func minimumIsTheDocumentedOne() {
        // docs/remote-controls.md says 0.6 s; the recognizer and this rule read the same constant.
        #expect(PlayPauseHold.minimumPressDuration == 0.6)
    }
}
