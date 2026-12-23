import BrowserCore
import Foundation
import Testing

/// The toolbar's controls never move (owner, 2026-11-07): what the page offers sits in one fixed slot
/// in the address field, and this rule decides what it shows.
@Suite struct MenuLayoutTests {
    @Test("A field with the page's focus offers Send Enter, even over a playing video")
    func focusedFieldWins() {
        #expect(MenuContext.pick(field: .focused, hasVideo: true, isMediaPlaying: true) == .sendEnter)
        #expect(MenuContext.pick(field: .focused, hasVideo: false, isMediaPlaying: false) == .sendEnter)
    }

    /// The walkthrough's YouTube search: the search box the user filled stayed in the page while
    /// the video played, and Play Video, the way into the native player, was never offered.
    @Test("A filled field that lost the focus gives way to a playing video")
    func playingVideoBeatsUnfocusedField() {
        #expect(MenuContext.pick(field: .remembered, hasVideo: true, isMediaPlaying: true) == .playVideo)
    }

    @Test("A filled field that lost the focus still offers Send Enter when no video plays")
    func unfocusedFieldWithoutPlayback() {
        #expect(MenuContext.pick(field: .remembered, hasVideo: true, isMediaPlaying: false) == .sendEnter)
        #expect(MenuContext.pick(field: .remembered, hasVideo: false, isMediaPlaying: true) == .sendEnter)
    }

    @Test("Undo Skip, offered for seconds after a skip, comes before Play Video, not before a field being typed in")
    func undoSkip() {
        #expect(MenuContext.pick(field: nil, hasVideo: true, isMediaPlaying: true, canUndoSkip: true) == .undoSkip)
        #expect(
            MenuContext.pick(field: .remembered, hasVideo: true, isMediaPlaying: true, canUndoSkip: true) == .undoSkip)
        #expect(
            MenuContext.pick(field: .focused, hasVideo: true, isMediaPlaying: true, canUndoSkip: true) == .sendEnter)
    }

    @Test("A page with a video offers Play Video; a page with neither leaves the slot empty")
    func videoOrNothing() {
        #expect(MenuContext.pick(field: nil, hasVideo: true, isMediaPlaying: false) == .playVideo)
        #expect(MenuContext.pick(field: nil, hasVideo: false, isMediaPlaying: false) == nil)
    }
}

/// The page menu (DESIGN.md, The page menu): twelve rows in a fixed order, Zoom first. Rows 1, 2, 8
/// and 9 adjust the page and keep the menu open; the rest go somewhere and close it. Dark and Pointer
/// Mode open their choices, and a choice closes the menu.
@Suite struct PageMenuTests {
    @Test("The rows, Zoom first, in the design's order, Reader's two beside the rows they stand by")
    func order() {
        #expect(
            PageMenuRow.allCases == [
                .zoom, .reader, .readAloud, .dark, .readerTheme, .hideItems, .clearOverlays, .find, .topAndBottom,
                .blockAds, .requestDesktop, .pointerMode, .magnifier, .websiteSettings,
            ])
        #expect(PageMenuRow.magnifier.actions() == [.magnifier])
        #expect(PageMenu.rows(inReader: false).contains(.magnifier), "the lens is offered on a page")
        #expect(PageMenuRow.zoom.actions() == [.zoomOut, .zoomReset, .zoomIn])
        #expect(PageMenuRow.topAndBottom.actions() == [.scrollToTop, .scrollToBottom])
    }

    @Test("The rows that adjust keep the menu open; every other row closes it")
    func behaviour() {
        let staysOpen: Set<PageMenuRow> = [.zoom, .reader, .blockAds, .requestDesktop]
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

    @Test("Pointer Mode offers Smart Focus, Pointer, Clicks Only and Keyboard, and nothing else")
    func pointerMode() {
        #expect(
            PageMenuRow.pointerMode.actions() == [
                .sitePointerMode(.smartFocus), .sitePointerMode(.pointer), .sitePointerMode(.clicksOnly),
                .sitePointerMode(.keys),
            ])
        #expect(PageMenu.row(of: .sitePointerMode(.clicksOnly)) == .pointerMode)
    }

    @Test("The menu opens on Zoom, and only the page menu's buttons have a row")
    func focusAndRows() {
        #expect(PageMenu.row(of: PageMenu.initialFocus) == .zoom)
        #expect(PageMenu.row(of: .home) == nil)
        #expect(PageMenu.row(of: .tabHistory) == nil)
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
