import Testing

@testable import BrowserCore

/// The Remote Controls Guide said what the remote did weeks before
/// (docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md): a held Select "switches to Scroll
/// mode" when it had stepped through four modes since 2026-11-09, and a held Play/Pause "plays the
/// video" when over playing media it opens the menu. Its rows were literal strings nothing checked.
/// Now they come from the code that handles the input, and these hold them to it.
@Suite struct ControlsGuideTests {
    @Test("The held Select's row lists every mode the hold steps through, in the hold's order")
    func holdSelectFollowsTheCycle() {
        let steps = ControlsGuide.holdSelectSteps
        // Link mode was the step the old guide never named.
        #expect(steps == [.pointer, .links, .clicksOnly, .scroll])
        for (step, next) in zip(steps, steps.dropFirst()) {
            #expect(step.next == next, "the guide's order is the order a hold goes")
        }
        #expect(steps.last?.next == .pointer, "the last step goes round to the pointer, so none is missing")
    }

    @Test("The held Play/Pause's row says both of its cases, and the browser acts by the same rule")
    func holdPlayPauseHasTwoCases() {
        #expect(ControlsGuide.holdPlayPause == [.menuOverMedia, .playVideo])
        // Over playing media a tap belongs to the media, so the hold is the way to the menu.
        #expect(PlayPauseHold.action(isMediaPlaying: true) == .menuOverMedia)
        #expect(PlayPauseHold.action(isMediaPlaying: false) == .playVideo)
    }

    @Test("The guide's button says Start Browsing only at a first launch; from Help it says Done")
    func button() {
        // Opened from Help over a page being browsed, "Start Browsing" made no sense.
        #expect(!ControlsGuide.Opener.firstLaunch.buttonIsDone)
        #expect(ControlsGuide.Opener.help.buttonIsDone)
        #expect(ControlsGuide.Opener.settings.buttonIsDone)
    }
}
