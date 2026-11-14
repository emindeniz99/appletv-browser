import BrowserCore
import Foundation
import Testing

/// The menu's buttons never move (owner, 2026-11-07): what changes sits in a fixed context slot and four
/// tab thumbnails, so these rules decide what those show.
@Suite struct MenuLayoutTests {
    @Test("A field being typed into offers Send Enter, even on a page with a video")
    func fieldWins() {
        #expect(MenuContext.pick(hasActiveField: true, hasVideo: true) == .sendEnter)
        #expect(MenuContext.pick(hasActiveField: true, hasVideo: false) == .sendEnter)
    }

    @Test("A page with a video offers Play Video; a page with neither leaves the slot empty")
    func videoOrNothing() {
        #expect(MenuContext.pick(hasActiveField: false, hasVideo: true) == .playVideo)
        #expect(MenuContext.pick(hasActiveField: false, hasVideo: false) == nil)
    }

    @Test("The current tab comes first, then the most recently used ones")
    func currentThenRecent() {
        let picked = RecentTabs.pick(current: 3, used: [3, 1, 5], all: [1, 2, 3, 4, 5, 6])
        #expect(picked == [3, 1, 5, 6])
    }

    @Test("Tabs not used yet fill the row newest first, and closed tabs are skipped")
    func fillsWithNewest() {
        let picked = RecentTabs.pick(current: 1, used: [9, 1], all: [1, 2, 3])
        #expect(picked == [1, 3, 2])
    }

    @Test("Never more than four, never one twice")
    func limit() {
        let picked = RecentTabs.pick(current: 2, used: [2, 2, 7, 6], all: Array(1...8))
        #expect(picked == [2, 7, 6, 8])
        #expect(RecentTabs.pick(current: nil, used: [], all: [Int]()).isEmpty)
    }

    @Test("Mobile is on for the iPad and iPhone agents and switches between them and Desktop")
    func mobileSwitch() {
        #expect(UserAgentMode.iPad.isMobile && UserAgentMode.iPhone.isMobile)
        #expect(!UserAgentMode.desktop.isMobile && !UserAgentMode.appleTV.isMobile)
        #expect(UserAgentMode.desktop.toggledMobile == .iPad)
        #expect(UserAgentMode.appleTV.toggledMobile == .iPad)
        #expect(UserAgentMode.iPhone.toggledMobile == .desktop)
        #expect(UserAgentMode.iPad.toggledMobile == .desktop)
    }
}

/// The page menu (DESIGN.md, The page menu): eleven rows in a fixed order, Zoom first. Rows 1 to 3,
/// 8 and 9 adjust the page and keep the menu open; the rest go somewhere and close it.
@Suite struct PageMenuTests {
    @Test("Eleven rows, Zoom first, in the design's order")
    func order() {
        #expect(
            PageMenuRow.allCases == [
                .zoom, .reader, .dark, .hideItems, .clearOverlays, .find, .topAndBottom, .blockAds, .requestDesktop,
                .pointerMode, .websiteSettings,
            ])
        #expect(PageMenuRow.zoom.actions() == [.zoomOut, .zoomReset, .zoomIn])
        #expect(PageMenuRow.topAndBottom.actions() == [.scrollToTop, .scrollToBottom])
    }

    @Test("The rows that adjust keep the menu open; every other row closes it")
    func behaviour() {
        let staysOpen: Set<PageMenuRow> = [.zoom, .reader, .dark, .blockAds, .requestDesktop]
        for row in PageMenuRow.allCases {
            for action in row.actions() + row.actions(hasHiddenItems: true) {
                #expect(
                    action.menuBehavior.keepsMenuOpen == staysOpen.contains(row),
                    "\(action) on \(row) must \(staysOpen.contains(row) ? "keep the menu open" : "close the menu")")
            }
        }
    }

    @Test("Hide Distracting Items becomes Show Hidden Items once the site has some")
    func hiddenItems() {
        #expect(PageMenuRow.hideItems.actions(hasHiddenItems: false) == [.hideItems])
        #expect(PageMenuRow.hideItems.actions(hasHiddenItems: true) == [.showHiddenItems])
        #expect(PageMenu.row(of: .showHiddenItems) == .hideItems)
    }

    @Test("Pointer Mode offers Smart Focus, Pointer and Clicks Only, and nothing else")
    func pointerMode() {
        #expect(
            PageMenuRow.pointerMode.actions() == [
                .sitePointerMode(.smartFocus), .sitePointerMode(.pointer), .sitePointerMode(.clicksOnly),
            ])
        #expect(PageMenu.row(of: .sitePointerMode(.clicksOnly)) == .pointerMode)
    }

    @Test("The menu opens on Zoom, and only the page menu's buttons have a row")
    func focusAndRows() {
        #expect(PageMenu.row(of: PageMenu.initialFocus) == .zoom)
        #expect(PageMenu.row(of: .home) == nil)
        #expect(PageMenu.row(of: .toggleMode) == nil)
        #expect(PageMenu.row(of: .siteSettings) == .websiteSettings)
    }
}

/// The Zoom row shows the level the page is drawn at. An automatic fit is for one load and is not
/// the site's zoom, so the row must not read "Default (175%)" over a page drawn at 100%.
@Suite struct PageZoomLevelTests {
    @Test("A fitted page shows its own level, and Select can put it back to Default")
    func fitted() {
        let level = PageZoomLevel.of(page: 1.0, site: nil, defaultZoom: 1.75)
        #expect(level == PageZoomLevel(zoom: 1.0, kind: .fitted))
        #expect(level.percent == 100)
        #expect(level.canReset)
        // Fit Narrow Pages grows a page: fitted too.
        #expect(PageZoomLevel.of(page: 2.0, site: nil, defaultZoom: 1.75).kind == .fitted)
    }

    @Test("Default Page Zoom with no zoom of the site's is Default, and Select has nothing to reset")
    func standard() {
        let level = PageZoomLevel.of(page: 1.75, site: nil, defaultZoom: 1.75)
        #expect(level.kind == .standard)
        #expect(!level.canReset)
    }

    @Test("A zoom the owner set is the site's, even when it equals Default Page Zoom")
    func site() {
        #expect(PageZoomLevel.of(page: 1.75, site: 1.75, defaultZoom: 1.75).kind == .site)
        #expect(PageZoomLevel.of(page: 1.5, site: 1.5, defaultZoom: 1.75) == PageZoomLevel(zoom: 1.5, kind: .site))
        #expect(PageZoomLevel.of(page: 1.5, site: 1.5, defaultZoom: 1.75).canReset)
    }
}
