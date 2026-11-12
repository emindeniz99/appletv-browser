import BrowserCore
import Testing

/// The app switcher's card shows the app's last frame. Before 2026-11-08 the app covered itself
/// only for the shown tab, so a private tab's video in the native player showed on the card
/// (docs/bugs/2026-11-08-app-switcher-private-video.md). Each case below is private content that
/// reaches the screen another way.
@Suite struct PrivacyCoverTests {
    private func screen(
        shown: Bool = false, player: Bool = false, overPage: Bool = false, privateTabs: Bool = false
    ) -> PrivacyCover.Screen {
        PrivacyCover.Screen(
            shownTabIsPrivate: shown, playerTabIsPrivate: player, hasScreenOverPage: overPage,
            hasPrivateTabs: privateTabs)
    }

    @Test("A private tab on screen is covered")
    func shownPrivateTab() {
        #expect(PrivacyCover.isNeeded(screen(shown: true, privateTabs: true)))
    }

    @Test("A private tab's native player is covered, whatever tab is shown under it or after it")
    func privatePlayer() {
        // Picture in Picture keeps the player while a normal tab is shown.
        #expect(PrivacyCover.isNeeded(screen(player: true, privateTabs: true)))
        // No private tab left while the player still has a private video: closing the tab ends
        // Picture in Picture (NativePlayerSession), but the cover must not rest on that.
        #expect(PrivacyCover.isNeeded(screen(player: true)))
    }

    @Test("A screen over a normal tab is covered while private tabs exist: it may show their snapshots")
    func screenOverNormalTab() {
        #expect(PrivacyCover.isNeeded(screen(overPage: true, privateTabs: true)))
    }

    @Test("A normal tab shows on the card: its page, its player, and the screens over it with no private tab")
    func normalTabIsNotCovered() {
        #expect(!PrivacyCover.isNeeded(screen()))
        #expect(!PrivacyCover.isNeeded(screen(privateTabs: true)))
        #expect(!PrivacyCover.isNeeded(screen(overPage: true)))
    }

    @Test("A profile with a PIN, and Guest, are covered whatever shows: the card must not show them")
    func lockedProfile() {
        let normal = PrivacyCover.Screen(
            shownTabIsPrivate: false, playerTabIsPrivate: false, hasScreenOverPage: false, hasPrivateTabs: false,
            profileIsLocked: true)
        #expect(PrivacyCover.isNeeded(normal))
    }
}
