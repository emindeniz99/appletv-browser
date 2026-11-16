//
//  Sidebar.swift
//  BrowserCore
//
//  The sidebar's rules (DESIGN.md, The sidebar; design stage 6b): which rows it shows, top to
//  bottom, for one side of the "N Tabs | Private N" switch; where focus starts and where it goes
//  after a close; its two widths; and Move, which lifts a tab row and carries it. The view draws
//  them (`SidebarView` in the app); the order of the tabs is `TabOrder`, which All Tabs shares.
//

import Foundation

/// One row of the sidebar, top to bottom.
public enum SidebarRow: Hashable, Sendable {
    /// The profile's picture and name; only from the second profile on.
    case profile
    /// The "N Tabs | Private N" switch.
    case sideSwitch
    /// New Tab, "New Private Tab" on the Private side. It never scrolls away.
    case newTab
    /// A tab of the side shown.
    case tab(UUID)
    /// The pinned rows at the bottom.
    case bookmarks, savedForLater, history, settings
}

public enum SidebarRows {
    /// Bookmarks, Save for Later, History and Settings, pinned under the tabs in this order: iPad
    /// and visionOS Safari list Bookmarks, Reading List and History in their sidebars.
    public static let pinned: [SidebarRow] = [.bookmarks, .savedForLater, .history, .settings]

    /// Whether the profile row shows: with one profile nothing about profiles shows (owner,
    /// 2026-11-14; DESIGN.md, Profiles), so it needs a second one. Guest keeps it, since its picture
    /// is the way back to a profile, as in the menu today.
    public static func showsProfile(profileCount: Int, isGuest: Bool) -> Bool {
        isGuest || profileCount > 1
    }

    /// Every row for `side`, top to bottom. Only that side's tabs are listed, so a private title
    /// never shows on the normal side; an empty side shows New Tab and nothing else above the pinned
    /// rows.
    public static func rows(order: TabOrder, side: TabSide, showsProfile: Bool) -> [SidebarRow] {
        (showsProfile ? [.profile] : []) + [.sideSwitch, .newTab] + order.ids(on: side).map(SidebarRow.tab) + pinned
    }

    /// Where the sidebar opens: on the side of the current tab, with focus on its row (DESIGN.md,
    /// Focus: "The sidebar opens: the current tab's row"). With no current tab, the normal side's
    /// first tab, else New Tab.
    public static func opening(order: TabOrder, current: UUID?) -> (side: TabSide, focus: SidebarRow) {
        let side = order.openingSide(current: current)
        let ids = order.ids(on: side)
        if let current, ids.contains(current) { return (side, .tab(current)) }
        return (side, ids.first.map(SidebarRow.tab) ?? .newTab)
    }

    /// Where focus goes after the tab at `index` of the side was closed, given the side's tabs
    /// now: the row that took its place (the next one), the last row when it was the last, and New
    /// Tab when the side is empty. The sidebar stays open either way.
    public static func focusAfterClose(at index: Int, remaining: [UUID]) -> SidebarRow {
        guard !remaining.isEmpty else { return .newTab }
        return .tab(remaining[min(max(0, index), remaining.count - 1)])
    }
}

/// Where focus lands when a Left press opens the sidebar (owner, 2026-11-16): on the row nearest, by
/// height, to the control the press came from, as tvOS's focus engine moves toward where you
/// pressed. From the toolbar, at the top of the screen, that is the top row; from a start page
/// tile, the row at the tile's height; from a page's leading edge, the row level with the highlight
/// or the pointer. The current tab's row in the middle was a jump. Select on the toolbar's Sidebar
/// button and the Play/Pause cycle still open on the current tab's row (`SidebarRows.opening`), as
/// the TV app opens its sidebar on the section you are in.
public enum SidebarEntry {
    /// A row that takes focus, as it lies on screen: its top, its bottom and its leading edge.
    public struct Row: Equatable, Sendable {
        public let minY: Double
        public let maxY: Double
        public let minX: Double

        public init(minY: Double, maxY: Double, minX: Double) {
            self.minY = minY
            self.maxY = maxY
            self.minX = minX
        }

        var midY: Double { (minY + maxY) / 2 }
    }

    /// The index of the row in `rows` whose middle is nearest to `height`, the middle of the control
    /// the press came from. Rows level with each other are the switch's segments, Tabs then Private:
    /// focus enters on the selected one, `side`, as tvOS enters a segmented control on its selected
    /// segment. Nil when there is none.
    public static func nearest(to height: Double, among rows: [Row], side: TabSide) -> Int? {
        guard let best = rows.map({ abs($0.midY - height) }).min() else { return nil }
        // Level within a few points: the segments' frames differ by half a point (simulator), and
        // two rows one above the other are 80 apart.
        let level = rows.indices.filter { abs(abs(rows[$0].midY - height) - best) <= 4 }
            .sorted { rows[$0].minX < rows[$1].minX }
        return side == .private ? level.last : level.first
    }

    /// The height a Left at a page's leading edge comes from: the highlight's middle in smart focus,
    /// the pointer's with the pointer. Smart focus with no highlight on screen comes from no
    /// control, and the sidebar opens on the current tab's row (nil).
    public static func pageHeight(isSmartFocus: Bool, highlightMidY: Double?, pointerY: Double) -> Double? {
        isSmartFocus ? highlightMidY : pointerY
    }
}

/// The sidebar's two widths (DESIGN.md, Layout): the wide one by default, the narrow one to compare
/// on the TV in stage 7. In both the panel sits a gutter in from the screen's leading edge, and its
/// content starts on the safe area.
public enum SidebarWidth: String, CaseIterable, Sendable {
    case wide, narrow

    /// The glass panel's width.
    public var panel: Double {
        switch self {
        case .wide: SpacingToken.sidebarPanelWidth.value
        case .narrow: SpacingToken.sidebarPanelWidthNarrow.value
        }
    }

    /// The width of what the panel holds: icons, titles, the switch.
    public var content: Double {
        switch self {
        case .wide: SpacingToken.sidebarWidth.value
        case .narrow: SpacingToken.sidebarWidthNarrow.value
        }
    }

    /// The panel's leading edge on the screen, and its top: half the safe area in from the edge,
    /// so the panel's padding brings its content to the safe area.
    public static let panelLeading = SpacingToken.safeSide.value / 2
    public static let panelTop = SpacingToken.safeTop.value / 2

    /// The padding inside the panel, on each side of the content.
    public var inset: Double { (panel - content) / 2 }

    /// Where the toolbar goes beside the open sidebar (DESIGN.md, The toolbar): half a gutter past
    /// the panel, to the trailing safe area, never wider than it is alone; its address field gives up
    /// what the toolbar loses, down to `addressWidthMin`. Beside the wide sidebar: 1140 pt from x
    /// 700, `toolbarWidthBesideSidebar`, with a 616 pt field.
    public var toolbarBeside: (leading: Double, width: Double, addressWidth: Double) {
        let leading = Self.panelLeading + panel + SpacingToken.gutter.value / 2
        let alone = ToolbarLayout.width
        let width = min(alone, SpacingToken.canvasWidth.value - SpacingToken.safeSide.value - leading)
        let address = max(SpacingToken.addressWidthMin.value, SpacingToken.addressWidth.value - (alone - width))
        return (leading, width, address)
    }
}

/// Move on a tab row (DESIGN.md, The sidebar): the row lifts, Up and Down carry it one place at a
/// time within its side, and Select or Back drops it where it is, as the Home Screen keeps an app
/// where it was carried (owner, 2026-11-15). Each step moves the tab at once, so dropping is only
/// ending the move.
public struct TabMove: Equatable, Sendable {
    public let id: UUID
    /// Where it is now, among its side's tabs; at first the place it was lifted from.
    public private(set) var position: Int

    public init(id: UUID, origin: Int) {
        self.id = id
        position = origin
    }

    /// Carries the row `delta` places (Up is -1), within the `count` tabs of its side. False when it
    /// is already at that end, so nothing moves.
    public mutating func carry(_ delta: Int, count: Int) -> Bool {
        let next = min(max(0, position + delta), max(0, count - 1))
        guard next != position else { return false }
        position = next
        return true
    }
}
