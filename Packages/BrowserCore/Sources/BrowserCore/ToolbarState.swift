//
//  ToolbarState.swift
//  BrowserCore
//
//  When the toolbar shows (DESIGN.md, When the toolbar shows; design stage 6a). Four states: hidden,
//  the reading pill, expanded (the whole toolbar, focus in it) and expanded with the sidebar. The
//  remote's inputs and the page's changes are events; each one gives the next state and, when focus
//  must move, where to. There is no idle timer: the expanded toolbar lasts until Down, Back or the
//  end of the Play/Pause cycle sends focus back to the page (owner, 2026-11-13). The pill's own
//  4 s is a deadline the app keeps (`pillDeadline`), not a timer that collapses anything you use.
//

import Foundation

public enum ToolbarState: Equatable, Sendable {
    /// Nothing: the rest of the time, and always over a playing video.
    case hidden
    /// The reading pill: while a page loads, and for 4 s after the load ends or the site changes.
    case pill
    /// The whole toolbar, with focus in it (on the start page, focus may be on its shelves).
    case expanded
    /// The toolbar beside the open sidebar (stage 6b).
    case expandedWithSidebar

    public var isExpanded: Bool { self == .expanded || self == .expandedWithSidebar }
}

/// What raised the expanded toolbar; Back reads it (`BackPress`).
public enum ToolbarRaise: Equatable, Sendable {
    case playPause
    /// A fresh swipe up, or Up, while the scroller under the pointer was already at its top.
    case upAtTop
    /// Back on a tab's first page that no other tab opened: the next Back leaves the app.
    case back
    /// The start page, where the toolbar stays.
    case startPage
    /// Left at the page's leading edge opened the sidebar, the toolbar beside it (stage 6b).
    case leftAtEdge
}

/// Where focus goes after an event.
public enum ToolbarFocus: Equatable, Sendable {
    /// The address field, where the expanded toolbar starts (DESIGN.md, Focus table).
    case address
    /// The page: the pointer or the highlight, or the start page's shelves.
    case page
    /// The current tab's row in the sidebar (stage 6b).
    case sidebar
}

public enum ToolbarEvent: Equatable, Sendable {
    /// Play/Pause, the cycle's next step. `focusInToolbar`: on the start page focus may be on a
    /// shelf with the toolbar up, and then the first step only moves focus to the address.
    case playPause(focusInToolbar: Bool)
    /// A fresh swipe up or Up while the page was already at its top.
    case upAtTop
    /// Back on a tab's first page with nothing to go back to (`BackPress.raiseToolbar`).
    case backOnFirstPage
    /// Back while the toolbar or the sidebar has focus (`BackPress.collapseToolbar`, `closeSidebar`).
    case back
    /// The toolbar's Sidebar button: opens the sidebar, or closes it when it is open.
    case sidebarButton
    /// Left with nothing more to the left and the page at its leading edge: the sidebar, as in the
    /// TV app (DESIGN.md, The sidebar).
    case leftAtEdge
    /// Down from the toolbar on a page.
    case down
    /// A page was chosen from the toolbar's screens (the search screen, a shelf): focus to the page.
    case pageChosen
    /// The tab's start page came or went.
    case startPage(Bool)
    case loadStarted
    case loadFinished
    /// The page on screen is now of another site, or another tab is shown.
    case siteChanged
    /// The app's timer for `pillDeadline` fired.
    case pillTimeout
    /// A video plays in the page, or stopped. Nothing shows over it by itself.
    case videoPlaying(Bool)
    /// An element of the page went full screen, or came back.
    case fullScreen(Bool)
}

public struct ToolbarMachine: Equatable, Sendable {
    /// How long the pill stays after a load ends or the site changes.
    public static let pillVisible: TimeInterval = MotionToken.readingPillVisible.value

    public private(set) var state: ToolbarState = .hidden
    public private(set) var raisedBy: ToolbarRaise?
    /// When the pill may go, while it shows for a finished load or a site change.
    public private(set) var pillDeadline: TimeInterval?
    public private(set) var isStartPage = false
    public private(set) var isLoading = false
    /// The sidebar exists (stage 6b): the cycle is page, toolbar, sidebar, page; without it, page,
    /// toolbar, page.
    public let hasSidebar: Bool
    private var isVideoPlaying = false
    private var isFullScreen = false

    public init(hasSidebar: Bool = false) {
        self.hasSidebar = hasSidebar
    }

    /// Nothing shows by itself over a playing video or page full screen.
    private var pillIsSuppressed: Bool { isVideoPlaying || isFullScreen }

    /// Takes in `event` at `now` (seconds, any monotonic clock); where focus must go, or nil to
    /// leave it.
    @discardableResult
    public mutating func handle(_ event: ToolbarEvent, now: TimeInterval) -> ToolbarFocus? {
        switch event {
        case .playPause(let focusInToolbar):
            switch state {
            case .hidden, .pill:
                return raise(.playPause)
            case .expanded where !focusInToolbar:
                return .address
            case .expanded:
                if hasSidebar {
                    state = .expandedWithSidebar
                    return .sidebar
                }
                return endCycle(now: now)
            case .expandedWithSidebar:
                return endCycle(now: now)
            }
        case .upAtTop:
            guard !state.isExpanded, !isStartPage else { return nil }
            return raise(.upAtTop)
        case .sidebarButton:
            switch state {
            case .expanded where hasSidebar:
                state = .expandedWithSidebar
                return .sidebar
            case .expandedWithSidebar:
                state = .expanded
                return nil
            default:
                return nil
            }
        case .leftAtEdge:
            guard hasSidebar, !state.isExpanded, !isStartPage else { return nil }
            state = .expandedWithSidebar
            raisedBy = .leftAtEdge
            return .sidebar
        case .backOnFirstPage:
            guard !state.isExpanded else { return nil }
            return raise(.back)
        case .back:
            switch state {
            case .expandedWithSidebar:
                state = .expanded
                return .address
            case .expanded where !isStartPage:
                return collapse(now: now)
            default:
                return nil
            }
        case .down:
            guard state.isExpanded, !isStartPage else { return nil }
            return collapse(now: now)
        case .pageChosen:
            // A tab or a page chosen from the sidebar closes it. On the start page the toolbar
            // stays, and focus goes to the shelves.
            if state == .expandedWithSidebar, isStartPage {
                state = .expanded
                return .page
            }
            guard state.isExpanded, !isStartPage else { return nil }
            return collapse(now: now)
        case .startPage(let shown):
            guard shown != isStartPage else { return nil }
            isStartPage = shown
            if shown {
                state = .expanded
                raisedBy = .startPage
                pillDeadline = nil
                return nil
            }
            raisedBy = nil
            return collapse(now: now)
        case .loadStarted:
            isLoading = true
            if state == .hidden, !pillIsSuppressed, !isStartPage { state = .pill }
            return nil
        case .loadFinished:
            isLoading = false
            showPill(now: now)
            return nil
        case .siteChanged:
            showPill(now: now)
            return nil
        case .pillTimeout:
            guard state == .pill, !isLoading, now >= pillDeadline ?? 0 else { return nil }
            state = .hidden
            pillDeadline = nil
            return nil
        case .videoPlaying(let playing):
            isVideoPlaying = playing
            if playing, state == .pill { state = .hidden }
            return nil
        case .fullScreen(let full):
            isFullScreen = full
            if full, state == .pill { state = .hidden }
            return nil
        }
    }

    private mutating func raise(_ by: ToolbarRaise) -> ToolbarFocus {
        state = .expanded
        raisedBy = by
        return .address
    }

    /// The last step of the Play/Pause cycle: back to the page. On the start page the toolbar stays.
    private mutating func endCycle(now: TimeInterval) -> ToolbarFocus {
        if isStartPage {
            state = .expanded
            return .page
        }
        return collapse(now: now)
    }

    /// Focus back to the page: the pill while the page still loads or its 4 s are not over.
    private mutating func collapse(now: TimeInterval) -> ToolbarFocus {
        raisedBy = nil
        let pillDue = isLoading || (pillDeadline.map { now < $0 } ?? false)
        state = pillDue && !pillIsSuppressed && !isStartPage ? .pill : .hidden
        if state == .hidden { pillDeadline = nil }
        return .page
    }

    /// A finished load or a site change: the pill, for `pillVisible` from now.
    private mutating func showPill(now: TimeInterval) {
        guard !isStartPage else { return }
        pillDeadline = now + Self.pillVisible
        if state == .hidden, !pillIsSuppressed { state = .pill }
    }
}

/// A swipe up on the touch surface that raises the toolbar (DESIGN.md, When the toolbar shows): only
/// a fresh one, that began while the scroller under the pointer was already at its top. A swipe that
/// scrolls the page to its top stops there and raises nothing, so scrolling up never opens the
/// toolbar by accident. Whether the scroller is at its top is known only after the page answers, so
/// the answer and the travel can come in either order.
public struct UpSwipe: Equatable, Sendable {
    /// Touch points up the surface before the swipe counts: about a ninth of the surface, less than
    /// one smart-focus move (`LinkSwipe`, 260), more than a thumb that rests and drifts.
    public static let travel: Double = 120
    /// Points down the surface that make it no swipe up at all.
    public static let slack: Double = 12

    /// Whether the scroller was at its top when the touch began; nil while the page has not said.
    private var startedAtTop: Bool?
    private var up: Double = 0
    private var isOver = true

    public init() {}

    /// A touch began. `atTop` is false when the page's own scroll view is not at its top, nil when
    /// that is so and the page is asked about the scroller under the pointer.
    public mutating func began(atTop: Bool?) {
        startedAtTop = atTop
        up = 0
        isOver = atTop == false
    }

    /// The page's answer for this touch; true when it raises the toolbar now.
    public mutating func answered(atTop: Bool) -> Bool {
        guard !isOver, startedAtTop == nil else { return false }
        startedAtTop = atTop
        if !atTop { isOver = true }
        return fires()
    }

    /// The finger moved `dy` points (negative is up); true when it raises the toolbar now.
    public mutating func moved(dy: Double) -> Bool {
        guard !isOver else { return false }
        up -= dy
        if up < -Self.slack {
            isOver = true
            return false
        }
        return fires()
    }

    /// The touch ended.
    public mutating func ended() { isOver = true }

    private mutating func fires() -> Bool {
        guard startedAtTop == true, up >= Self.travel else { return false }
        isOver = true
        return true
    }
}
