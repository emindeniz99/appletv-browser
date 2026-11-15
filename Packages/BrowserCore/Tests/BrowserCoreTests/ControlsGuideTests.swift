import Testing

@testable import BrowserCore

/// The Remote Controls Guide said what the remote did weeks before
/// (docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md): a held Select "switches to Scroll
/// mode" when it had stepped through four modes since 2026-11-09, and a held Play/Pause "plays the
/// video" when over playing media it opened the menu. Its rows were literal strings nothing checked.
/// Now they come from the code that handles the input, and these hold them to it. Design stage 6d
/// rewrote it for the toolbar and the sidebar, which replaced the menu.
@Suite struct ControlsGuideTests {
    @Test("The held Select's row names the two modes a hold switches between, from the default")
    func holdSelectFollowsTheRule() {
        // It listed four modes in a cycle until the hold became a switch (2026-11-14).
        #expect(ControlsGuide.holdSelectModes == [.smartFocus, .pointer])
        let back = HeldSelect.action(
            mode: .pointer, isScrolling: false, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        #expect(back == .grabElseSmartFocus, "a second hold leads back to the first mode, so none is missing")
    }

    @Test("The Play/Pause row follows the cycle: the toolbar, the sidebar beside it, the page")
    func playPauseFollowsTheCycle() {
        // It said "Open the menu" for two stages after the toolbar replaced the menu.
        #expect(ControlsGuide.playPauseCycle == [.toolbar, .sidebar, .page])
    }

    @Test("The held Play/Pause's row says both of its cases, and the browser acts by the same rule")
    func holdPlayPauseHasTwoCases() {
        #expect(ControlsGuide.holdPlayPause == [.toolbarOverMedia, .playVideo])
        // Over playing media a tap belongs to the media, so the hold is the way to the toolbar.
        #expect(PlayPauseHold.action(isMediaPlaying: true) == .toolbarOverMedia)
        #expect(PlayPauseHold.action(isMediaPlaying: false) == .playVideo)
    }

    @Test("The guide covers the inputs that reach the toolbar and the sidebar")
    func rows() {
        #expect(
            ControlsGuide.Row.allCases == [
                .swipe, .click, .holdSelect, .playPause, .holdPlayPause, .back, .upAtTop, .leftAtEdge,
            ])
    }
}
