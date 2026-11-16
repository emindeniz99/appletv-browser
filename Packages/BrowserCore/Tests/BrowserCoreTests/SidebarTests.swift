import BrowserCore
import Foundation
import Testing

/// The sidebar's rows (DESIGN.md, The sidebar). They hold what the owner decided: nothing about
/// profiles with one profile, a private title never on the normal side, focus on the current tab
/// when it opens and on the next row after a close, and the same order as All Tabs.
@Suite struct SidebarTests {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()
    private let d = UUID()

    /// Normal a, c; private b, d, in the one order.
    private var order: TabOrder {
        TabOrder([(a, false), (b, true), (c, false), (d, true)])
    }

    @Test("With one profile there is no profile row; from the second profile on it comes first")
    func profileRowFromTheSecondProfile() {
        #expect(!SidebarRows.showsProfile(profileCount: 1, isGuest: false))
        #expect(SidebarRows.showsProfile(profileCount: 2, isGuest: false))
        // Guest's picture is the way back to a profile.
        #expect(SidebarRows.showsProfile(profileCount: 1, isGuest: true))

        let one = SidebarRows.rows(order: order, side: .normal, showsProfile: false)
        #expect(one == [.sideSwitch, .newTab, .tab(a), .tab(c), .bookmarks, .savedForLater, .history, .settings])
        let two = SidebarRows.rows(order: order, side: .normal, showsProfile: true)
        #expect(two == [.profile] + one)
    }

    @Test("The normal side lists no private tab, and the private side no normal one")
    func eachSideListsItsOwnTabs() {
        let normal = SidebarRows.rows(order: order, side: .normal, showsProfile: true)
        let privateRows = SidebarRows.rows(order: order, side: .private, showsProfile: true)
        #expect(!normal.contains(.tab(b)) && !normal.contains(.tab(d)))
        #expect(
            privateRows == [
                .profile, .sideSwitch, .newTab, .tab(b), .tab(d), .bookmarks, .savedForLater, .history, .settings,
            ])
    }

    @Test("The tab rows are All Tabs' order, a move included")
    func sameOrderAsAllTabs() {
        var moved = order
        moved.move(c, toPosition: 0)
        let rows = SidebarRows.rows(order: moved, side: .normal, showsProfile: false)
        let tabRows = rows.filter { $0 != .sideSwitch && $0 != .newTab && !SidebarRows.pinned.contains($0) }
        #expect(tabRows == moved.ids(on: .normal).map(SidebarRow.tab))
        #expect(moved.ids(on: .normal) == [c, a])
    }

    @Test("An empty private side shows only New Private Tab above the pinned rows")
    func emptyPrivateSide() {
        let normalOnly = TabOrder([(a, false)])
        #expect(
            SidebarRows.rows(order: normalOnly, side: .private, showsProfile: false)
                == [.sideSwitch, .newTab, .bookmarks, .savedForLater, .history, .settings])
    }

    @Test("It opens on the current tab's side with focus on its row")
    func opensOnTheCurrentTab() {
        let onPrivate = SidebarRows.opening(order: order, current: d)
        #expect(onPrivate.side == .private)
        #expect(onPrivate.focus == .tab(d))
        let onNormal = SidebarRows.opening(order: order, current: c)
        #expect(onNormal.side == .normal)
        #expect(onNormal.focus == .tab(c))
        let none = SidebarRows.opening(order: order, current: nil)
        #expect(none.side == .normal)
        #expect(none.focus == .tab(a))
    }

    /// The sidebar as it lies with a second profile (66 pt rows from y 72, as the simulator draws
    /// it): the profile row, the switch's two segments, New Tab, two tab rows, Settings at the foot.
    private static let entryRows: [SidebarEntry.Row] = [
        .init(minY: 72, maxY: 138, maxX: 660),  // 0 profile
        .init(minY: 162, maxY: 216, maxX: 370),  // 1 "2 Tabs"
        .init(minY: 162, maxY: 216, maxX: 640),  // 2 "Private"
        .init(minY: 240, maxY: 306, maxX: 660),  // 3 New Tab
        .init(minY: 320, maxY: 386, maxX: 660),  // 4 first tab
        .init(minY: 400, maxY: 466, maxX: 660),  // 5 second tab, the current one
        .init(minY: 954, maxY: 1020, maxX: 660),  // 6 Settings
    ]

    @Test("Left from the toolbar lands on the top row, not on the current tab's row in the middle")
    func leftFromTheToolbarLandsOnTheTopRow() {
        // The toolbar's controls are 66 pt from y 72: their middle is 105.
        #expect(SidebarEntry.nearest(to: 105, among: Self.entryRows) == 0)
    }

    @Test("Left from a tile lands on the row at the tile's height")
    func leftFromATileLandsAtItsHeight() {
        #expect(SidebarEntry.nearest(to: 350, among: Self.entryRows) == 4)
        #expect(SidebarEntry.nearest(to: 440, among: Self.entryRows) == 5)
        // Far below the tab rows, the pinned row there, not the last tab.
        #expect(SidebarEntry.nearest(to: 1000, among: Self.entryRows) == 6)
    }

    @Test("Of the switch's two segments, a Left from the right lands on the trailing one, the nearer")
    func switchSegmentsTieToTheTrailingOne() {
        #expect(SidebarEntry.nearest(to: 189, among: Self.entryRows) == 2)
        #expect(SidebarEntry.nearest(to: 189, among: Array(Self.entryRows.reversed())) == 4)
        #expect(SidebarEntry.nearest(to: 189, among: []) == nil)
    }

    @Test("After a close focus goes to the next row, the last when it was last, New Tab when none is left")
    func focusAfterClose() {
        // a, c, e: closing c (index 1) leaves a, e; focus goes to e, the row that took its place.
        let e = UUID()
        #expect(SidebarRows.focusAfterClose(at: 1, remaining: [a, e]) == .tab(e))
        // Closing the last row goes to the one above it.
        #expect(SidebarRows.focusAfterClose(at: 2, remaining: [a, c]) == .tab(c))
        #expect(SidebarRows.focusAfterClose(at: 0, remaining: []) == .newTab)
    }

    @Test("At both widths the content starts on the safe area and fits in the panel")
    func widthsKeepTheSafeArea() {
        for width in SidebarWidth.allCases {
            #expect(SidebarWidth.panelLeading + width.inset == SpacingToken.safeSide.value)
            #expect(width.content + 2 * width.inset == width.panel)
        }
        #expect(SidebarWidth.wide.panel == 640 && SidebarWidth.wide.content == 560)
        #expect(SidebarWidth.narrow.panel == 490 && SidebarWidth.narrow.content == 410)
        #expect(SidebarWidth.panelTop == SpacingToken.safeTop.value / 2)
    }

    @Test("Beside the sidebar the toolbar takes the width left, and its address field never goes under 560 pt")
    func toolbarBesideSidebar() {
        let wide = SidebarWidth.wide.toolbarBeside
        #expect(wide.leading == 700)
        #expect(wide.width == SpacingToken.toolbarWidthBesideSidebar.value)
        #expect(wide.addressWidth == 616)
        // The toolbar ends on the trailing safe area.
        #expect(wide.leading + wide.width == SpacingToken.canvasWidth.value - SpacingToken.safeSide.value)
        let narrow = SidebarWidth.narrow.toolbarBeside
        #expect(narrow.leading > SidebarWidth.panelLeading + SidebarWidth.narrow.panel)
        #expect(narrow.width <= ToolbarLayout.width)
        for width in SidebarWidth.allCases {
            #expect(width.toolbarBeside.addressWidth >= SpacingToken.addressWidthMin.value)
        }
    }

    @Test("Move carries a row one place at a time within its side and stops at the ends")
    func moveCarries() {
        var move = TabMove(id: a, origin: 1)
        let up = move.carry(-1, count: 3)
        #expect(up && move.position == 0)
        let pastTheTop = move.carry(-1, count: 3)
        #expect(!pastTheTop, "the first row cannot go higher")
        let down = move.carry(1, count: 3)
        let downAgain = move.carry(1, count: 3)
        #expect(down && downAgain && move.position == 2)
        let pastTheEnd = move.carry(1, count: 3)
        #expect(!pastTheEnd, "the last row cannot go lower")
    }
}
