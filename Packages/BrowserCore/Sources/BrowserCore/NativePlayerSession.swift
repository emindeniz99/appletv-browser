//
//  NativePlayerSession.swift
//  BrowserCore
//
//  One video in the native player, from Play Video until it stops: where the player is (full
//  screen or in Picture in Picture), when the session ends, and what around it ends it. AVKit
//  dismisses the full-screen player as Picture in Picture starts, so "the player left the screen"
//  no longer means "the viewer is done"; this type keeps the two apart (docs/engine.md, Picture in
//  Picture).
//

public struct NativePlayerSession: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        case fullScreen
        case pictureInPicture
    }

    /// Something outside the player that may end the session.
    public enum Event: Equatable, Sendable {
        /// The tab whose page owned the video was closed.
        case ownerTabClosed
        /// That tab committed another document: the page video the player would hand back to is gone.
        case ownerNavigated
        /// A profile with a PIN locked again (Lock After, or the TV slept with Ask at Launch).
        case profileLocked
        /// Another profile was opened.
        case profileSwitched
        /// Another video asked for the native player (Play Video, a held Play/Pause, a page's
        /// full-screen request). The browser keeps one player.
        case anotherVideo
        /// The video played to its end. AVKit on tvOS leaves the player open on a black screen with
        /// no controls until a press (C60); the TV app closes a single film instead.
        case playedToEnd
    }

    /// The video came from a private tab.
    public let isPrivate: Bool
    public private(set) var place: Place = .fullScreen
    public private(set) var hasEnded = false
    /// The owner tab was closed or showed another document, or its profile was left or locked: no
    /// page video to hand the time back to.
    public private(set) var ownerIsGone = false

    public init(isPrivate: Bool) {
        self.isPrivate = isPrivate
    }

    /// Where the player stopped is kept for the next time (a resume position, checkpoints, Continue
    /// Watching) only for a normal tab. A private tab's video, in Picture in Picture or not,
    /// leaves no position behind (docs/privacy.md, Private tabs).
    public var savesPosition: Bool { !isPrivate }

    /// When the session ends, the page video gets the player's time back, unless its page is gone.
    public var handsBack: Bool { !ownerIsGone }

    /// The owner tab's media stays suspended for the player: while its page is the one the video
    /// came from, its own copy must not play beside the small window. Another document's media is
    /// not that video.
    public var holdsOwnerMedia: Bool { !hasEnded && !ownerIsGone }

    public var isInPictureInPicture: Bool { !hasEnded && place == .pictureInPicture }

    /// AVKit is about to move the video into the small window. The full-screen player is dismissed
    /// right after, and that dismissal must not end the session.
    public mutating func pictureInPictureWillStart() {
        guard !hasEnded else { return }
        place = .pictureInPicture
    }

    /// Picture in Picture did not start. Returns whether the session ends: it does when the
    /// full-screen player has already gone, leaving nothing on screen to watch.
    public mutating func pictureInPictureFailed(playerIsPresented: Bool) -> Bool {
        guard !hasEnded else { return false }
        place = .fullScreen
        return playerIsPresented ? false : end()
    }

    /// The small window went away. Brought back full screen (`playerIsPresented`), the session
    /// goes on at the same position; closed, it ends, as Menu ends a full-screen player.
    public mutating func pictureInPictureDidStop(playerIsPresented: Bool) -> Bool {
        guard !hasEnded else { return false }
        place = .fullScreen
        return playerIsPresented ? false : end()
    }

    /// The full-screen player left the screen (Menu, or a dismiss from code). Returns whether the
    /// session ends: not while the video plays on in Picture in Picture.
    public mutating func playerDismissed() -> Bool {
        guard !hasEnded, place == .fullScreen else { return false }
        return end()
    }

    /// Returns whether `event` ends the session now.
    ///
    /// - A closed normal tab: the video plays on; the player needs nothing from the page, and the
    ///   position is saved when it stops. A closed private tab ends it: the private session may end
    ///   with that tab, and its video must not stay on screen after what showed it was closed.
    /// - Another document in the owner tab: plays on, without a hand-back.
    /// - A PIN lock or a profile switch: the person who chose the video may be gone. It ends without
    ///   a hand-back: the page would get the video back, a live stream playing again, for whoever
    ///   is at the TV now (docs/bugs/2026-12-01-profile-switch-old-audio.md).
    /// - Another video: it replaces this one.
    /// - The video's end: the player closes, full screen or in the small window, and the page gets
    ///   its video back at the end, so the site's own end of film (a next episode, a replay
    ///   screen) follows.
    public mutating func handle(_ event: Event) -> Bool {
        guard !hasEnded else { return false }
        switch event {
        case .ownerTabClosed:
            ownerIsGone = true
            return isPrivate ? end() : false
        case .ownerNavigated:
            ownerIsGone = true
            return false
        case .profileLocked, .profileSwitched:
            ownerIsGone = true
            return end()
        case .anotherVideo, .playedToEnd:
            return end()
        }
    }

    /// Ends the session; true the first time only, so the player stops and reports once.
    public mutating func end() -> Bool {
        guard !hasEnded else { return false }
        hasEnded = true
        return true
    }
}
