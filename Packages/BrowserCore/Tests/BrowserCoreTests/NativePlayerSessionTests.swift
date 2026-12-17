import BrowserCore
import Testing

/// Picture in Picture (owner, 2026-11-12): the native player's video goes to a corner and the
/// browser comes back under it. AVKit dismisses the full-screen player as the small window starts,
/// which before this looked exactly like the viewer closing the player: the session would stop,
/// save and hand the time back while the video was still meant to play.
@Suite struct NativePlayerSessionTests {

    @Test("Going into Picture in Picture keeps the session: the video plays on from its position")
    func pictureInPictureKeepsPlaying() {
        var session = NativePlayerSession(isPrivate: false)
        session.pictureInPictureWillStart()
        // AVKit's own dismissal of the full-screen player, and any later dismissal the browser
        // runs (a menu or panel closing over the page while the small window plays).
        let firstDismissalEnds = session.playerDismissed()
        let laterDismissalEnds = session.playerDismissed()
        #expect(!firstDismissalEnds)
        #expect(!laterDismissalEnds)
        #expect(session.isInPictureInPicture)
        #expect(!session.hasEnded)
    }

    @Test("Full Screen from the small window brings the same session back; Menu then ends it")
    func backToFullScreen() {
        var session = NativePlayerSession(isPrivate: false)
        session.pictureInPictureWillStart()
        _ = session.playerDismissed()
        let stopEnds = session.pictureInPictureDidStop(playerIsPresented: true)
        #expect(!stopEnds)
        #expect(session.place == .fullScreen)
        let menuEnds = session.playerDismissed()
        #expect(menuEnds)
        #expect(session.hasEnded)
    }

    @Test("Closing the small window ends the session, so the position is saved and handed back")
    func closingTheSmallWindowEnds() {
        var session = NativePlayerSession(isPrivate: false)
        session.pictureInPictureWillStart()
        _ = session.playerDismissed()
        let closeEnds = session.pictureInPictureDidStop(playerIsPresented: false)
        #expect(closeEnds)
        #expect(session.handsBack)
        // The stop is reported once: a second report (AVKit's dismissal callback, say) finds the
        // session over and does not save or hand back again.
        let secondStopEnds = session.pictureInPictureDidStop(playerIsPresented: false)
        let dismissalEnds = session.playerDismissed()
        #expect(!secondStopEnds)
        #expect(!dismissalEnds)
    }

    @Test("A start that fails leaves the player up, or ends a session with nothing left on screen")
    func failedStart() {
        var up = NativePlayerSession(isPrivate: false)
        up.pictureInPictureWillStart()
        let upEnds = up.pictureInPictureFailed(playerIsPresented: true)
        #expect(!upEnds)
        #expect(up.place == .fullScreen)

        var gone = NativePlayerSession(isPrivate: false)
        gone.pictureInPictureWillStart()
        _ = gone.playerDismissed()
        let goneEnds = gone.pictureInPictureFailed(playerIsPresented: false)
        #expect(goneEnds)
    }

    @Test("A PIN profile that locks ends the video, in the small window and full screen")
    func pinLockEnds() {
        // Whoever unlocked the profile may have left; their video must not stay over the picker.
        var pip = NativePlayerSession(isPrivate: false)
        pip.pictureInPictureWillStart()
        let pipEnds = pip.handle(.profileLocked)
        #expect(pipEnds)
        #expect(!pip.isInPictureInPicture)

        var full = NativePlayerSession(isPrivate: false)
        let fullEnds = full.handle(.profileLocked)
        #expect(fullEnds)

        var switched = NativePlayerSession(isPrivate: true)
        switched.pictureInPictureWillStart()
        let switchEnds = switched.handle(.profileSwitched)
        #expect(switchEnds)
    }

    @Test("A profile switch or lock hands no time back to the page, full screen or in the small window")
    func switchAndLockHandNothingBack() {
        // The hand-back lifts the player's suspension and can play a live stream in the page again.
        // After a switch that page belongs to the profile being left, and after a lock to someone
        // who may have gone: the next person heard it (docs/bugs/2026-12-01-profile-switch-old-audio.md).
        for event in [NativePlayerSession.Event.profileSwitched, .profileLocked] {
            var full = NativePlayerSession(isPrivate: false)
            let fullEnds = full.handle(event)
            #expect(fullEnds)
            #expect(!full.handsBack, "full screen, \(event)")

            var pip = NativePlayerSession(isPrivate: false)
            pip.pictureInPictureWillStart()
            let pipEnds = pip.handle(event)
            #expect(pipEnds)
            #expect(!pip.handsBack, "Picture in Picture, \(event)")
        }
    }

    @Test("A private tab's video saves no position, wherever it plays")
    func privateSavesNothing() {
        // The resume key, the 10 s checkpoints and Continue Watching all hang on this: a private
        // video's small window that plays for an hour must leave no position behind.
        var session = NativePlayerSession(isPrivate: true)
        #expect(!session.savesPosition)
        session.pictureInPictureWillStart()
        #expect(!session.savesPosition)
        #expect(NativePlayerSession(isPrivate: false).savesPosition)
    }

    @Test("Closing the owner tab: a normal tab's video plays on, a private tab's ends with it")
    func closingTheOwnerTab() {
        // A normal video needs nothing from its page; its position is saved when it stops.
        var normal = NativePlayerSession(isPrivate: false)
        normal.pictureInPictureWillStart()
        let normalEnds = normal.handle(.ownerTabClosed)
        #expect(!normalEnds)
        #expect(normal.isInPictureInPicture)
        #expect(!normal.handsBack)
        #expect(!normal.holdsOwnerMedia)

        // The last private tab takes the private session with it; the video must not outlive the
        // tab the viewer closed to leave nothing behind.
        var secret = NativePlayerSession(isPrivate: true)
        secret.pictureInPictureWillStart()
        let secretEnds = secret.handle(.ownerTabClosed)
        #expect(secretEnds)
        #expect(!secret.handsBack)
    }

    @Test("The owner tab showing another page: the video plays on, with no hand-back and the new page's media free")
    func ownerNavigates() {
        var session = NativePlayerSession(isPrivate: false)
        session.pictureInPictureWillStart()
        #expect(session.holdsOwnerMedia)
        let navigationEnds = session.handle(.ownerNavigated)
        #expect(!navigationEnds)
        #expect(session.isInPictureInPicture)
        // The page video that would take the time back is gone with its document.
        #expect(!session.handsBack)
        // Holding the new document's media for a video it does not have would stop its own.
        #expect(!session.holdsOwnerMedia)
    }

    @Test("Another video replaces the one in the small window, whose page gets its time back")
    func anotherVideoReplaces() {
        var session = NativePlayerSession(isPrivate: false)
        session.pictureInPictureWillStart()
        let replaced = session.handle(.anotherVideo)
        #expect(replaced)
        #expect(session.handsBack)
    }

    @Test("A video that plays to its end closes the player and hands the end back (C60)")
    func playedToEndCloses() {
        // AVKit on tvOS leaves the player open on a black screen at the end; the session ends,
        // so the player closes, the page gets its video at the end and the position is forgotten.
        var session = NativePlayerSession(isPrivate: false)
        let ends = session.handle(.playedToEnd)
        #expect(ends)
        #expect(session.hasEnded)
        #expect(session.handsBack)
        // Reported once: Menu or AVKit's dismissal afterwards finds the session over.
        let dismissalEnds = session.playerDismissed()
        #expect(!dismissalEnds)
    }

    @Test("At the end in Picture in Picture the small window closes too, and the page gets the end")
    func playedToEndInPictureInPicture() {
        var session = NativePlayerSession(isPrivate: false)
        session.pictureInPictureWillStart()
        _ = session.playerDismissed()
        let ends = session.handle(.playedToEnd)
        #expect(ends)
        #expect(!session.isInPictureInPicture)
        #expect(session.handsBack)
    }

    @Test("A video whose page is gone still closes at its end, with nothing handed back")
    func playedToEndAfterThePageLeft() {
        var session = NativePlayerSession(isPrivate: false)
        _ = session.handle(.ownerNavigated)
        let ends = session.handle(.playedToEnd)
        #expect(ends)
        #expect(!session.handsBack)
    }

    @Test("An ended session ignores everything after: the player stops and reports once")
    func endedIgnoresEvents() {
        var session = NativePlayerSession(isPrivate: false)
        let first = session.end()
        let second = session.end()
        #expect(first)
        #expect(!second)
        session.pictureInPictureWillStart()
        #expect(!session.isInPictureInPicture)
        let lockEnds = session.handle(.profileLocked)
        let closeEnds = session.handle(.ownerTabClosed)
        #expect(!lockEnds)
        #expect(!closeEnds)
        #expect(!session.holdsOwnerMedia)
    }
}
