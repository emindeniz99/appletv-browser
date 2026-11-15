//
//  MediaDoublePress.swift
//  BrowserCore
//
//  Play/Pause pressed twice while page media plays raises the toolbar (owner, 2026-11-15; design
//  C of docs/bugs/2026-11-08-held-play-pause-missed.md). On the Apple TV a press over playing
//  page media never reaches the app: tvOS sends it to WebKit's Now Playing player as a
//  MediaRemote command, and WebKit gives it to the page's `navigator.mediaSession` handler for
//  `play` or `pause`. The browser's page script registers those handlers (and wraps any the page
//  sets), so each press arrives here as a media command, after it has played or paused the media
//  as before. Two commands close together are a double press: the toolbar comes up, and since
//  each press toggled the media, it is back where it was before the first.
//
//  A second press can also reach the app as a press, when WebKit has already told tvOS that the
//  media paused. Then the app's own Play/Pause raises the toolbar as on any page, and the media,
//  which the first press paused, is put back (`pressReachedApp`).
//

import Foundation

public struct MediaDoublePress: Sendable {
    /// The longest gap between the two presses, in seconds: "about half a second" (owner).
    /// XCUIRemote's two presses in a row came 0.17 to 0.20 s apart (docs/remote-controls.md), and a
    /// person's double press is slower than that.
    public static let window: Double = 0.5

    /// What a page's media session was asked to do.
    public enum Command: String, Equatable, Sendable, CaseIterable {
        case play, pause

        /// The command that puts back what this one did.
        public var undo: Command { self == .play ? .pause : .play }
    }

    /// The first command of a possible double press, and when it came.
    private var first: (command: Command, time: Double)?

    public init() {}

    /// A media command came at `time`. True when it is the second of two within `window`: the
    /// toolbar comes up. The command itself has already toggled the media, so after two it is as
    /// it was. A third press starts over.
    public mutating func command(_ command: Command, at time: Double) -> Bool {
        if let first, time - first.time >= 0, time - first.time <= Self.window {
            self.first = nil
            return true
        }
        first = (command, time)
        return false
    }

    /// A Play/Pause press reached the app at `time`. When a media command came less than `window`
    /// before it, this press is the second of a double: the app raises the toolbar as it does for a
    /// press, and puts back the returned command's work (the first press toggled the media).
    /// Nil for a press on its own.
    public mutating func pressReachedApp(at time: Double) -> Command? {
        defer { first = nil }
        guard let first, time - first.time >= 0, time - first.time <= Self.window else { return nil }
        return first.command
    }
}
