//
//  ControlsGuide.swift
//  BrowserCore
//
//  What the Remote Controls Guide (Settings > Siri Remote) lists, taken from the code that handles
//  each input, so the guide cannot drift from it again
//  (docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md): the held Select's two modes are
//  `HeldSelect`'s, the Play/Pause cycle's steps are `ToolbarMachine`'s, and the held Play/Pause's
//  two cases are `PlayPauseHold`'s, which the browser asks before it acts. The app turns each into
//  its words with exhaustive switches, so a new case does not build until the guide says it.
//

/// What a held Play/Pause does on a page (`BrowserViewController.handlePlayPauseHold`).
public enum PlayPauseHold: CaseIterable, Equatable, Sendable {
    /// Media plays in the page, a tab behind it, or Picture in Picture: tvOS gives a Play/Pause
    /// tap to the media, so the hold raises the toolbar, and the media plays on under it.
    case toolbarOverMedia
    /// Nothing plays: the video under the pointer or the highlight, or the page's main video, opens
    /// in the native player.
    case playVideo

    public static func action(isMediaPlaying: Bool) -> PlayPauseHold {
        isMediaPlaying ? .toolbarOverMedia : .playVideo
    }

    /// How long, in seconds, Play/Pause is held before it is a hold
    /// (`BrowserViewController.playPauseHold`).
    public static let minimumPressDuration = 0.6

    /// Whether a Play/Pause press the tap took was a hold all the same: one that lasted
    /// `minimumPressDuration` or more. The hold recognizer decides from a main-thread timer, and on
    /// a busy first launch the press ended before it fired, so a press held 1.19 s was read as a
    /// tap (docs/bugs/2026-11-15-held-play-pause-read-as-tap.md). The press's own timestamps are
    /// not late. A press whose length is unknown is a tap.
    public static func isHold(pressLasted seconds: Double?) -> Bool {
        guard let seconds else { return false }
        return seconds >= minimumPressDuration
    }
}

public enum ControlsGuide {
    /// A row of the guide, in the order it shows them.
    public enum Row: CaseIterable, Equatable, Sendable {
        case swipe, click, holdSelect, playPause, holdPlayPause, back, upAtTop, leftAtEdge
    }

    /// The modes a held Select goes between on a page, from the default: smart focus, then the
    /// pointer it shows (`HeldSelect`), until a hold leads back to smart focus.
    public static var holdSelectModes: [SitePointerMode] {
        let hold = HeldSelect.action(
            mode: .smartFocus, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        guard case .showPointer(let pointer) = hold else { return [.smartFocus] }
        return [.smartFocus, pointer]
    }

    /// Where one press of Play/Pause takes a page.
    public enum PlayPauseStep: Equatable, Sendable {
        /// The toolbar, focus on the address.
        case toolbar
        /// The sidebar beside the toolbar.
        case sidebar
        /// Back to the page.
        case page
    }

    /// The Play/Pause cycle from a page, as the toolbar's state machine runs it: each press until
    /// the page is back.
    public static var playPauseCycle: [PlayPauseStep] {
        var machine = ToolbarMachine(hasSidebar: true)
        var steps: [PlayPauseStep] = []
        for _ in 0..<4 {
            machine.handle(.playPause(focusInToolbar: machine.state.isExpanded), now: 0)
            let step: PlayPauseStep =
                switch machine.state {
                case .expanded: .toolbar
                case .expandedWithSidebar: .sidebar
                case .hidden, .pill: .page
                }
            steps.append(step)
            if step == .page { break }
        }
        return steps
    }

    /// The held Play/Pause's cases, in the order the guide says them.
    public static var holdPlayPause: [PlayPauseHold] { PlayPauseHold.allCases }
}
