import BrowserCore
import Foundation
import Testing

/// Only the four most recently used tabs kept a web view, so a viewer with two or three tabs open kept
/// every page running however long ago they looked at it, and the Apple TV warned of memory with only two
/// to four tabs open. A tab nobody looked at for five minutes now gives its web view up, but never at the
/// cost of something the viewer would notice: the page on screen, sound or video that goes on, the native
/// player's hand-back, or text they typed.
@Suite struct IdleTabsTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// A background tab with a web view, last shown `minutes` ago, with nothing else to keep it.
    private func idle(_ minutes: Double = 6) -> IdleTabs.Tab {
        IdleTabs.Tab(hasWebView: true, isShown: false, lastShown: now.addingTimeInterval(-minutes * 60))
    }

    @Test("A background tab unseen for five minutes gives up its web view")
    func idleTabIsFreed() {
        #expect(IdleTabs.keep(idle(), now: now) == nil)
        #expect(IdleTabs.keep(idle(IdleTabs.limit / 60), now: now) == nil)
    }

    @Test("A tab seen less than five minutes ago keeps it")
    func recentTabKept() {
        #expect(IdleTabs.keep(idle(4.9), now: now) == .recentlyShown)
    }

    @Test("The tab on screen is never freed, however long it has been on screen")
    func shownTabKept() {
        var tab = idle(60)
        tab.isShown = true
        #expect(IdleTabs.keep(tab, now: now) == .shown)
    }

    @Test("A tab whose web view is already gone has nothing to free")
    func noWebView() {
        var tab = idle()
        tab.hasWebView = false
        #expect(IdleTabs.keep(tab, now: now) == .noWebView)
    }

    @Test("A page still loading waits for a later check rather than losing its load")
    func loadingKept() {
        var tab = idle()
        tab.isLoading = true
        #expect(IdleTabs.keep(tab, now: now) == .loading)
    }

    @Test("Sound that goes on behind the shown tab keeps its tab")
    func playsBehindKept() {
        var tab = idle()
        tab.playsBehind = true
        #expect(IdleTabs.keep(tab, now: now) == .playsBehind)
    }

    @Test("A video in the native player or in Picture in Picture keeps the tab it came from")
    func nativePlayerKept() {
        // The page takes the player's time back when the player closes; a reloaded page would
        // start its video from the beginning.
        var tab = idle()
        tab.holdsNativePlayer = true
        #expect(IdleTabs.keep(tab, now: now) == .nativePlayer)
    }

    @Test("Media that was playing when the tab was left keeps it, so it plays on from there")
    func playingMediaKept() {
        var tab = idle()
        tab.hasPlayingMedia = true
        #expect(IdleTabs.keep(tab, now: now) == .playingMedia)
    }

    @Test("Text typed into the page keeps the tab: a reload would empty the field")
    func typedTextKept() {
        var tab = idle()
        tab.hasTypedText = true
        #expect(IdleTabs.keep(tab, now: now) == .typedText)
    }

    /// A sign-in or payment page opened as a window hands its result back to the page that opened
    /// it (`BroadcastChannel`, a `storage` event, a form the opener keeps): freed, the opener would
    /// reload and lose what it was waiting with. TV Bro spares such a tab too.
    @Test("A tab whose window is still open keeps its web view, however long ago it was shown")
    func openerOfAnOpenWindowKept() {
        var tab = idle(60)
        tab.hasOpenWindow = true
        #expect(IdleTabs.keep(tab, now: now) == .openWindow)
    }

    /// The four-engine cap took these tabs' web views while the idle rule kept them
    /// (docs/bugs/2026-12-07-engine-cap-drops-kept-tabs.md).
    @Test("The cap always keeps the native player's tab, and typed text and media left playing while it has room")
    func capKeepsWhatTheViewerWouldLose() {
        // Seen a moment ago: the cap does not wait five minutes, so only the reasons count.
        let recent = idle(0.1)
        #expect(IdleTabs.capKeep(recent) == .no)
        var player = recent
        player.holdsNativePlayer = true
        player.hasPlayingMedia = true
        #expect(IdleTabs.capKeep(player) == .always)
        var media = recent
        media.hasPlayingMedia = true
        #expect(IdleTabs.capKeep(media) == .kept)
        var typed = recent
        typed.hasTypedText = true
        #expect(IdleTabs.capKeep(typed) == .kept)
        var opener = recent
        opener.hasOpenWindow = true
        #expect(IdleTabs.capKeep(opener) == .kept)
        var gone = player
        gone.hasWebView = false
        #expect(IdleTabs.capKeep(gone) == .no)
    }

    @Test("A shorter limit from the test flag frees sooner, and the check comes often enough for it")
    func shorterLimit() {
        #expect(IdleTabs.keep(idle(0.5), now: now, limit: 20) == nil)
        #expect(IdleTabs.keep(idle(0.25), now: now, limit: 20) == .recentlyShown)
        #expect(IdleTabs.checkInterval(limit: IdleTabs.limit) == 30)
        #expect(IdleTabs.checkInterval(limit: 20) == 5)
        #expect(IdleTabs.checkInterval(limit: 1) == 1)
    }
}
