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
            mode: .pointer, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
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

/// The first launch's guide (C58) names four inputs a new user could not find: both walkthroughs
/// (docs/research/2026-12-17-new-user-walkthrough.md) looked them up in the Settings guide. Its rows
/// are the full guide's, drawn by the same view, in shorter words. Each line is held here to the
/// code that handles the press, so a change to `ToolbarMachine`, `PlayPauseHold`, `LinkActions` or
/// `BackPress` fails here before the first screen a new user sees says something untrue.
@Suite struct FirstLaunchGuideTests {
    @Test("The first launch shows the full guide's rows that a new user missed, Play/Pause first")
    func firstLaunchRows() {
        #expect(ControlsGuide.firstLaunchRows == [.playPause, .holdSelect, .holdPlayPause, .back])
        // Every row is one the full guide has, so the Settings guide repeats what the first launch said.
        #expect(ControlsGuide.firstLaunchRows.allSatisfy(ControlsGuide.Row.allCases.contains))
    }

    @Test("Play/Pause and its hold say what the toolbar's cycle and the hold's rule do, in that order")
    func playPauseAndItsHold() {
        // "The toolbar; again, the sidebar with your tabs and Settings; again, the page."
        #expect(ControlsGuide.playPauseCycle == [.toolbar, .sidebar, .page])
        // "Play the video full screen. While something plays, show the toolbar."
        #expect(Set(ControlsGuide.holdPlayPause) == [.playVideo, .toolbarOverMedia])
        #expect(PlayPauseHold.action(isMediaPlaying: false) == .playVideo)
        #expect(PlayPauseHold.action(isMediaPlaying: true) == .toolbarOverMedia)
    }

    @Test("Hold Select on a link opens its menu from the default mode, with a new tab and a bookmark in it")
    func holdSelectOnALink() {
        // The row says "On a link, its choices: open it in a new tab, bookmark it and more."
        #expect(ControlsGuide.holdSelectOpensLinkMenu)
        let rows = ControlsGuide.linkMenuRows
        #expect(rows.first == .openInNewTab)
        #expect(rows.contains(.addBookmark))
    }

    @Test("Back goes back a page, then raises the toolbar, then leaves the app; on the start page it leaves")
    func back() {
        // The row says "Go back a page. On a tab's first page, the toolbar comes up; Back again leaves
        // the app." The guide opens over the start page, where the toolbar is already up.
        #expect(ControlsGuide.backFromPage == [.goBack, .raiseToolbar, .leaveApp])
        #expect(ControlsGuide.backOnStartPage == .leaveApp)
    }

    @Test("The guide is due once per install, and never under the lock, a question or a test launch")
    func due() {
        #expect(FirstLaunchGuide.isDue(shown: false, skippedForTests: false, isCovered: false, isLocked: false))
        #expect(!FirstLaunchGuide.isDue(shown: true, skippedForTests: false, isCovered: false, isLocked: false))
        // Every UI test and e2e launch passes -WBTestNoRemoteGuide: the guide would take their first press.
        #expect(!FirstLaunchGuide.isDue(shown: false, skippedForTests: true, isCovered: false, isLocked: false))
        #expect(!FirstLaunchGuide.isDue(shown: false, skippedForTests: false, isCovered: true, isLocked: false))
        #expect(!FirstLaunchGuide.isDue(shown: false, skippedForTests: false, isCovered: false, isLocked: true))
    }
}
