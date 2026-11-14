//
//  FocusGuard.swift
//  BrowserCore
//
//  The browser's twice-a-second focus check. Focus was lost on several paths, and on the one
//  measured (Home from the menu, 2026-11-07) nothing was "unfocused": focus stayed on the
//  browsing surface, a full-screen view that the start page had just covered. Every press then
//  went to a view the user could not see, and a check for "nothing focused" never fired. So the
//  guard asks where focus is, not only whether there is any: it must be inside the screen on top.
//

import Foundation

public struct FocusGuard: Sendable {
    /// Where the focus system's focused item is.
    public enum Holder: Sendable {
        /// Nothing is focused.
        case none
        /// Inside the screen on top (the start page, the page's surface, or a presented panel).
        case onTop
        /// On a view the screen on top covers, or one that has left the screen.
        case covered
    }

    public enum Action: Equatable, Sendable {
        case nothing
        /// Ask the focus system to focus the screen on top again. `log` is true for the first
        /// recovery of a loss, so a loss is written to the diagnostics log once, not twice a second.
        case recover(log: Bool)
    }

    /// How long focus must stay off the screen on top before the guard acts. A screen that fades
    /// in (the start page takes 0.25 s) cannot take focus until it shows, and its own request
    /// moves focus then; the guard is for the paths where nothing asks again.
    public static let grace: TimeInterval = 0.4

    /// When the current loss was first seen, and whether it has been logged.
    private var lostSince: TimeInterval?
    private var isLogged = false

    public init() {}

    /// One check at time `now` (seconds, any monotonic clock). `isSettled` is false while the app
    /// is not in front or a screen is still being presented or dismissed: focus moves on its own
    /// then, and asking would fight the animation; a loss is timed again once it has settled.
    public mutating func check(holder: Holder, isSettled: Bool, now: TimeInterval) -> Action {
        guard isSettled, holder != .onTop else {
            lostSince = nil
            isLogged = false
            return .nothing
        }
        let since = lostSince ?? now
        lostSince = since
        guard now - since >= Self.grace else { return .nothing }
        defer { isLogged = true }
        return .recover(log: !isLogged)
    }
}

/// A layer of the browser that can hold focus (DESIGN.md, Elevation & Depth), back to front: the
/// page's surface, a native screen over the page (the start page or the error screen), the
/// toolbar (stage 6a) and the sidebar beside it (6b), a screen presented over all of them.
public enum FocusLayer: Equatable, Sendable {
    case surface
    case cover
    case toolbar
    /// The sidebar beside the toolbar (stage 6b).
    case sidebar
    case presented
}

/// What covers the page, for `FocusGuard.layers`.
public enum FocusCover: Equatable, Sendable {
    case startPage
    case errorScreen
}

extension FocusGuard {
    /// The layers where focus belongs now, the first being where the guard hands it back. A
    /// presented screen holds it alone. The expanded toolbar holds it over a page; on the start
    /// page the toolbar and the shelves share it, and focus goes back to the shelves, where a new
    /// tab starts. Otherwise the cover, else the surface.
    public static func layers(isPresenting: Bool, toolbar: ToolbarState, cover: FocusCover?) -> [FocusLayer] {
        if isPresenting { return [.presented] }
        // The open sidebar holds focus first, and the toolbar beside it may hold it too; the start
        // page's shelves stay reachable under them.
        if toolbar == .expandedWithSidebar { return [.sidebar, .toolbar] + (cover == .startPage ? [.cover] : []) }
        if cover == .startPage { return [.cover, .toolbar] }
        if toolbar.isExpanded { return [.toolbar] }
        return cover != nil ? [.cover] : [.surface]
    }
}
