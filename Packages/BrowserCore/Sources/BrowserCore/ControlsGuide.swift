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
    public static var holdSelectModes: [PointerMode] {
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

    /// The rows the first launch shows (C58), in its order: the four inputs both new-user
    /// walkthroughs had to look up (docs/research/2026-12-17-new-user-walkthrough.md, finding 1).
    /// The rest are in the full guide, Settings > Siri Remote > Remote Controls Guide.
    public static let firstLaunchRows: [Row] = [.playPause, .holdSelect, .holdPlayPause, .back]

    /// A held Select on a link opens the link menu from the default mode, the one a new user is in
    /// (`LinkActions.looksForLink`); what the first launch's Hold Select row says.
    public static var holdSelectOpensLinkMenu: Bool {
        LinkActions.looksForLink(
            HeldSelect.action(mode: .smartFocus, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false))
    }

    /// The first rows of that link menu in a normal tab, which the first launch's Hold Select row
    /// names: open in a new tab, then bookmark (after Open in New Private Tab).
    public static var linkMenuRows: [LinkActions.Row] {
        let hold = HeldSelect.action(
            mode: .smartFocus, isDragging: false, site: nil, profile: .smartFocus, voiceOver: false)
        return LinkActions.rows(isPrivate: false, isGuest: false, isBookmarked: false, isSaved: false, hold: hold)
    }

    /// Back from a page that has one before it, pressed until the app leaves, as `BackPress` runs
    /// it in a lone tab nobody opened: back a page, then on the first page the toolbar, then the
    /// Home Screen. What the first launch's Back row says.
    public static var backFromPage: [BackPress] {
        var steps: [BackPress] = []
        var toolbar = ToolbarState.hidden
        var raisedBy: ToolbarRaise?
        var canGoBack = true
        for _ in 0..<4 {
            let step = BackPress.action(
                toolbar: toolbar, raisedBy: raisedBy, isEmptyTab: false, canGoBack: canGoBack, hasOpener: false,
                hasOtherTabs: false)
            steps.append(step)
            switch step {
            case .goBack: canGoBack = false
            case .raiseToolbar: (toolbar, raisedBy) = (.expanded, .back)
            default: return steps
            }
        }
        return steps
    }

    /// Back on the start page of the only tab, where the first launch opens: the toolbar is up
    /// there, so the press leaves the app.
    public static var backOnStartPage: BackPress {
        BackPress.action(
            toolbar: .expanded, raisedBy: .startPage, isEmptyTab: true, canGoBack: false, hasOpener: false,
            hasOtherTabs: false)
    }
}

/// When the first launch shows its short guide to the remote (C58): once per install, the first
/// time the browser appears with nothing over it. Not per profile: the remote does the same in
/// every profile, a household that adds a profile has seen it, and the per-profile hints
/// (`TeachingHint`) still teach each profile where a hold applies. Not while the profile lock or a
/// question from the TV covers the browser: it waits for the next launch. Test launches skip it
/// (`-WBTestNoRemoteGuide`, part of every test launch's arguments) so no suite meets it.
public enum FirstLaunchGuide {
    /// The device's key (`<bundle id>.device`): true once the guide has shown on this install.
    public static let shownKey = "remoteGuide.shown"

    public static func isDue(shown: Bool, skippedForTests: Bool, isCovered: Bool, isLocked: Bool) -> Bool {
        !shown && !skippedForTests && !isCovered && !isLocked
    }
}
