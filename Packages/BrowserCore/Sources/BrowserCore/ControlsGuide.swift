//
//  ControlsGuide.swift
//  BrowserCore
//
//  What the Remote Controls Guide lists, taken from the code that handles each input, so the
//  guide cannot drift from it again (docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md):
//  the held Select's steps are `ModeCycle`'s, and the held Play/Pause's two cases are
//  `PlayPauseHold`'s, which the browser asks before it acts. The app turns each into its words
//  with exhaustive switches, so a new case does not build until the guide says it.
//

/// What a held Play/Pause does on a page (`BrowserViewController.handlePlayPauseHold`).
public enum PlayPauseHold: CaseIterable, Equatable, Sendable {
    /// Media plays in the page, a tab behind it, or Picture in Picture: tvOS gives a Play/Pause
    /// tap to the media, so the hold opens the menu, and the media plays on under it.
    case menuOverMedia
    /// Nothing plays: the video under the pointer, or the page's main video, opens in the native
    /// player.
    case playVideo

    public static func action(isMediaPlaying: Bool) -> PlayPauseHold {
        isMediaPlaying ? .menuOverMedia : .playVideo
    }
}

public enum ControlsGuide {
    /// A row of the guide, in the order it shows them.
    public enum Row: CaseIterable, Equatable, Sendable {
        case swipe, click, holdSelect, playPause, holdPlayPause, back, arrows, screenEdges
    }

    /// The held Select's steps, from the pointer round to the last step before it again: the
    /// order `ModeCycle.next` goes through.
    public static var holdSelectSteps: [ModeCycle] {
        var steps: [ModeCycle] = [.pointer]
        while let next = steps.last?.next, next != .pointer { steps.append(next) }
        return steps
    }

    /// The held Play/Pause's cases, in the order the guide says them.
    public static var holdPlayPause: [PlayPauseHold] { PlayPauseHold.allCases }

    /// Who opened the guide: its button says Start Browsing only at a profile's first launch,
    /// over nothing yet browsed; from Help or Settings it says Done.
    public enum Opener: Equatable, Sendable {
        case firstLaunch, help, settings

        public var buttonIsDone: Bool { self != .firstLaunch }
    }
}
