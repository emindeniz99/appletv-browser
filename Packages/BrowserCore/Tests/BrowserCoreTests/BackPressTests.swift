import BrowserCore
import Foundation
import Testing

/// What Back does once the page has nothing to take it (DESIGN.md, The remote). Before stage 6a Back
/// on a tab's first page closed the tab whenever another was open, so a page reached from the start
/// page vanished with the tab, and with one tab it showed the start page instead of leaving the app.
@Suite struct BackPressTests {
    private func press(
        toolbar: ToolbarState = .hidden, raisedBy: ToolbarRaise? = nil, isEmptyTab: Bool = false,
        canGoBack: Bool = false, hasOpener: Bool = false, hasOtherTabs: Bool = true
    ) -> BackPress {
        BackPress.action(
            toolbar: toolbar, raisedBy: raisedBy, isEmptyTab: isEmptyTab, canGoBack: canGoBack,
            hasOpener: hasOpener, hasOtherTabs: hasOtherTabs)
    }

    @Test("A page with history goes back a page")
    func goesBack() {
        #expect(press(canGoBack: true) == .goBack)
        #expect(press(toolbar: .pill, canGoBack: true, hasOpener: true) == .goBack)
    }

    @Test("A tab another tab opened returns there from its first page")
    func returnsToOpener() {
        #expect(press(hasOpener: true) == .returnToOpener)
    }

    @Test("A first page no tab opened raises the toolbar, even with other tabs open; nothing closes")
    func raisesToolbar() {
        #expect(press(hasOtherTabs: true) == .raiseToolbar)
        #expect(press(hasOtherTabs: false) == .raiseToolbar)
    }

    @Test("The Back right after the one that raised the toolbar leaves the app")
    func consecutiveBackLeaves() {
        #expect(press(toolbar: .expanded, raisedBy: .back) == .leaveApp)
    }

    @Test("A toolbar that Play/Pause or Up raised collapses on Back, even over a page with history")
    func collapses() {
        #expect(press(toolbar: .expanded, raisedBy: .playPause, canGoBack: true) == .collapseToolbar)
        #expect(press(toolbar: .expanded, raisedBy: .upAtTop) == .collapseToolbar)
    }

    @Test("The open sidebar closes first, wherever it is")
    func sidebarFirst() {
        #expect(press(toolbar: .expandedWithSidebar, raisedBy: .back) == .closeSidebar)
        #expect(press(toolbar: .expandedWithSidebar, isEmptyTab: true, hasOtherTabs: false) == .closeSidebar)
    }

    @Test("An empty tab returns to its opener, else closes to the previous tab, else leaves the app")
    func emptyTab() {
        let start = ToolbarState.expanded
        #expect(press(toolbar: start, raisedBy: .startPage, isEmptyTab: true, hasOpener: true) == .returnToOpener)
        #expect(press(toolbar: start, raisedBy: .startPage, isEmptyTab: true, hasOtherTabs: true) == .closeTab)
        #expect(press(toolbar: start, raisedBy: .startPage, isEmptyTab: true, hasOtherTabs: false) == .leaveApp)
    }
}

/// Which tab opened which: Back on a first page returns to it (owner, 2026-11-12 and 2026-11-13).
@Suite struct TabOpenersTests {
    let a = UUID()
    let b = UUID()
    let c = UUID()

    @Test("A link's tab keeps its opener after it loads; a New Tab loses it once it loads a page")
    func newTabUntilItLoads() {
        var openers = TabOpeners<UUID>()
        openers.opened(b, by: a, as: .link)
        openers.opened(c, by: a, as: .newTab)
        openers.loadedPage(b)
        openers.loadedPage(c)
        #expect(openers.opener(of: b) == a)
        #expect(openers.opener(of: c) == nil)
    }

    @Test("A closed opener is forgotten by the tabs it opened, and a closed tab by its own entry")
    func closing() {
        var openers = TabOpeners<UUID>()
        openers.opened(b, by: a, as: .link)
        openers.opened(c, by: b, as: .link)
        openers.closed(b)
        #expect(openers.opener(of: b) == nil)
        #expect(openers.opener(of: c) == nil)
    }

    @Test("A tab is never its own opener")
    func notItself() {
        var openers = TabOpeners<UUID>()
        openers.opened(a, by: a, as: .newTab)
        #expect(openers.opener(of: a) == nil)
    }

    @Test(
        "A page's window keeps its opener marked until the window closes; a tab the user opened from a link does not")
    func openWindows() {
        var openers = TabOpeners<UUID>()
        openers.opened(b, by: a, as: .window)
        openers.opened(c, by: b, as: .link)
        // The window moves through the provider's pages; it is still the opener's window.
        openers.loadedPage(b)
        #expect(openers.hasOpenWindow(a))
        #expect(openers.opener(of: b) == a)
        // A link the user opened in a new tab is no window of the page's.
        #expect(!openers.hasOpenWindow(b))
        openers.closed(b)
        #expect(!openers.hasOpenWindow(a))
    }
}

/// The focus guard hands focus back to the layer on top; stage 6a put the toolbar between the page
/// and the presented screens (DESIGN.md, Elevation & Depth).
@Suite struct FocusLayersTests {
    @Test("A presented screen holds focus alone, whatever is under it")
    func presented() {
        #expect(FocusGuard.layers(isPresenting: true, toolbar: .expanded, cover: .startPage) == [.presented])
    }

    @Test("The expanded toolbar over a page holds focus; the start page shares it, shelves first")
    func toolbar() {
        #expect(FocusGuard.layers(isPresenting: false, toolbar: .expanded, cover: nil) == [.toolbar])
        #expect(FocusGuard.layers(isPresenting: false, toolbar: .expanded, cover: .errorScreen) == [.toolbar])
        #expect(FocusGuard.layers(isPresenting: false, toolbar: .expanded, cover: .startPage) == [.cover, .toolbar])
    }

    @Test("The open sidebar holds focus first, then the toolbar beside it, then the start page's shelves")
    func sidebar() {
        #expect(
            FocusGuard.layers(isPresenting: false, toolbar: .expandedWithSidebar, cover: nil) == [.sidebar, .toolbar])
        #expect(
            FocusGuard.layers(isPresenting: false, toolbar: .expandedWithSidebar, cover: .startPage)
                == [.sidebar, .toolbar, .cover])
        #expect(FocusGuard.layers(isPresenting: true, toolbar: .expandedWithSidebar, cover: nil) == [.presented])
    }

    @Test("Without the toolbar: the cover, else the page's surface; the pill never takes focus")
    func page() {
        #expect(FocusGuard.layers(isPresenting: false, toolbar: .pill, cover: nil) == [.surface])
        #expect(FocusGuard.layers(isPresenting: false, toolbar: .hidden, cover: .errorScreen) == [.cover])
    }
}

/// The toolbar's controls keep their places and dim when they do not apply (owner, 2026-11-07), and
/// the toolbar fits DESIGN.md's 1244 points with at most ten stops.
@Suite struct ToolbarLayoutTests {
    @Test("The capsule's parts add up to DESIGN.md's toolbar width, inside the safe area")
    func width() {
        #expect(ToolbarLayout.width == SpacingToken.toolbarWidth.value)
        #expect(ToolbarLayout.width <= SpacingToken.canvasWidth.value - 2 * SpacingToken.safeSide.value)
    }

    @Test("The order is visionOS's: navigation, the field, actions, and nothing after them")
    func order() {
        // The old menu's More stood after the capsule until stage 6d removed the menu.
        #expect(ToolbarControl.groups.flatMap { $0 } == ToolbarControl.allCases)
        #expect(ToolbarControl.allCases.firstIndex(of: .address) == 4)
    }

    @Test("On a page with everything on offer there are at most ten stops; the address is in the middle")
    func stopsOnAPage() {
        let context = ToolbarContext(
            isStartPage: false, canGoBack: true, canGoForward: true, hasSite: true, offer: .playVideo,
            hasSidebar: true, hasShare: true)
        let stops = ToolbarLayout.stops(in: context)
        #expect(stops.count <= 10)
        #expect(stops.firstIndex(of: .address) == 4, "four moves from the sidebar")
    }

    @Test("The sidebar is always a stop; Share needs a page; Back needs history or the tab that opened this one")
    func sidebarShareAndBack() {
        // A tab a link opened, on its first page: Back returns to the tab that opened it, as the
        // remote's Back does (`BackPress.returnToOpener`), so the toolbar's Back is not dimmed there.
        let opened = ToolbarContext(
            isStartPage: false, canGoBack: false, canGoForward: false, hasSite: true, hasSidebar: true,
            hasShare: true, hasOpener: true)
        #expect(ToolbarLayout.isEnabled(.back, in: opened))
        #expect(ToolbarLayout.isEnabled(.sidebar, in: opened))
        #expect(ToolbarLayout.isEnabled(.share, in: opened))
        let alone = ToolbarContext(
            isStartPage: false, canGoBack: false, canGoForward: false, hasSite: true, hasSidebar: true,
            hasShare: true)
        #expect(!ToolbarLayout.isEnabled(.back, in: alone))
        let start = ToolbarContext(
            isStartPage: true, canGoBack: false, canGoForward: false, hasSite: false, hasSidebar: true,
            hasShare: false)
        #expect(ToolbarLayout.stops(in: start) == [.sidebar, .address, .newTab, .allTabs])
    }

    @Test("Focus leaves a control that dims for the nearest that applies, toward the address on a tie")
    func focusAfterDimming() {
        // Back until the first page: Back dims, Forward now applies and is as near as the Sidebar.
        let first = ToolbarContext(
            isStartPage: false, canGoBack: false, canGoForward: true, hasSite: true, hasSidebar: true,
            hasShare: true)
        #expect(ToolbarLayout.focus(after: .back, in: first) == .forward)
        // Forward until the last page: Back and the page menu are as near; the page menu is toward
        // the address.
        let last = ToolbarContext(
            isStartPage: false, canGoBack: true, canGoForward: false, hasSite: true, hasSidebar: true,
            hasShare: true)
        #expect(ToolbarLayout.focus(after: .forward, in: last) == .pageMenu)
        // On the start page Reload, Share and the page offer dim: the address is the nearest.
        let start = ToolbarContext(
            isStartPage: true, canGoBack: false, canGoForward: false, hasSite: false, hasSidebar: true)
        #expect(ToolbarLayout.focus(after: .reload, in: start) == .address)
        #expect(ToolbarLayout.focus(after: .pageMenu, in: start) == .address)
        #expect(ToolbarLayout.focus(after: .share, in: start) == .newTab)
        // A control that still applies keeps focus, so a context change elsewhere moves nothing.
        #expect(ToolbarLayout.focus(after: .back, in: last) == .back)
        for control in ToolbarControl.allCases {
            #expect(ToolbarLayout.isEnabled(ToolbarLayout.focus(after: control, in: start), in: start))
        }
    }

    @Test("A menu opened beside the open sidebar keeps the Sidebar button open too; otherwise one control is open")
    func openControls() {
        #expect(ToolbarLayout.isOpen(.sidebar, openControl: .pageMenu, sidebarOpen: true))
        #expect(ToolbarLayout.isOpen(.pageMenu, openControl: .pageMenu, sidebarOpen: true))
        #expect(!ToolbarLayout.isOpen(.share, openControl: .pageMenu, sidebarOpen: true))
        #expect(!ToolbarLayout.isOpen(.sidebar, openControl: .share, sidebarOpen: false))
        #expect(ToolbarLayout.isOpen(.share, openControl: .share, sidebarOpen: false))
    }

    @Test("On the start page what needs a page is dimmed: Back, Forward, the page menu, the offer, Reload")
    func startPage() {
        let context = ToolbarContext(
            isStartPage: true, canGoBack: false, canGoForward: false, hasSite: false, offer: .playVideo)
        #expect(ToolbarLayout.stops(in: context) == [.address, .newTab, .allTabs])
    }

    @Test("A page without a site has no page menu; a page with nothing to offer leaves the slot empty")
    func pageWithoutSite() {
        let context = ToolbarContext(isStartPage: false, canGoBack: false, canGoForward: false, hasSite: false)
        #expect(!ToolbarLayout.isEnabled(.pageMenu, in: context))
        #expect(!ToolbarLayout.isEnabled(.pageOffer, in: context))
        #expect(ToolbarLayout.isEnabled(.reload, in: context))
    }
}
