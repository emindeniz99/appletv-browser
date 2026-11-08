import BrowserCore
import Testing

/// The owner wants a radio in one tab to go on while browsing in another, but two sounds at once
/// and a hidden page starting a sound by itself are what pausing on a tab switch prevented.
@Suite struct TabSwitchMediaTests {
    @Test("Only a tab that plays sound and is set to Keep Playing goes on behind another tab")
    func keepsPlaying() {
        #expect(BackgroundMedia.keepsPlaying(choice: .keepPlaying, playsAudio: true))
        // The default is what the app always did: the tab's media stops while it is hidden.
        #expect(!BackgroundMedia.keepsPlaying(choice: .pause, playsAudio: true))
        // Nothing audible plays: suspended as before, so the page cannot start a sound unseen.
        #expect(!BackgroundMedia.keepsPlaying(choice: .keepPlaying, playsAudio: false))
    }

    @Test("Sound in the shown tab stops the sound behind it; muted or silent tabs stop nothing")
    func silenced() {
        let behind: [(id: Int, playsAudio: Bool)] = [(1, true), (2, false), (3, true)]
        #expect(BackgroundMedia.silenced(shownPlaysAudio: true, behind: behind) == [1, 3])
        #expect(BackgroundMedia.silenced(shownPlaysAudio: false, behind: behind).isEmpty)
        #expect(BackgroundMedia.silenced(shownPlaysAudio: true, behind: [(id: 2, playsAudio: false)]).isEmpty)
    }

    @Test("Play/Pause and Now Playing act on the shown tab's media first, else on the tab playing behind it")
    func owner() {
        #expect(BackgroundMedia.owner(shown: 1, shownHasMedia: true, behind: [2]) == 1)
        #expect(BackgroundMedia.owner(shown: 1, shownHasMedia: false, behind: [2, 3]) == 2)
        #expect(BackgroundMedia.owner(shown: 1, shownHasMedia: false, behind: []) == 1)
    }
}
