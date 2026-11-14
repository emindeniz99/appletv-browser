//
//  ControlsGuide.swift
//  BrowserCore
//
//  What the Remote Controls Guide lists, taken from the code that handles each input, so the
//  guide cannot drift from it again (docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md):
//  the held Select's two modes are `HeldSelect`'s, and the held Play/Pause's two cases are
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

    /// The modes a held Select goes between on a page, from the default: smart focus, then the
    /// pointer it shows (`HeldSelect`), until a hold leads back to smart focus.
    public static var holdSelectModes: [SitePointerMode] {
        let hold = HeldSelect.action(
            mode: .smartFocus, isScrolling: false, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        guard case .showPointer(let pointer) = hold else { return [.smartFocus] }
        return [.smartFocus, pointer]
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
