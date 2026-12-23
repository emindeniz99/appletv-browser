import BrowserCore
import Foundation
import Testing

/// The owner presses Zoom In several times in a row and wants the page menu to stay, with focus on
/// the button; Find, Website Settings and the like go somewhere, so the menu closes and must not
/// reopen there.
@Suite struct MenuActionsTests {
    private let tab = UUID()
    private let page = URL(string: "https://news.example/article")
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Adjustments keep the menu open and are remembered; going somewhere closes it and is not")
    func table() {
        let adjusts: [BrowserAction] = [
            .zoomIn, .zoomOut, .zoomReset, .toggleSiteBlocking, .reader, .siteRequestDesktop,
        ]
        for action in adjusts {
            #expect(action.menuBehavior == .adjusts, "\(action) must keep the menu open on itself")
        }
        let closes: [BrowserAction] = [
            .home, .back, .forward, .bookmarks, .history, .tabHistory, .newTab, .newPrivateTab, .settings,
            .siteSettings, .tabs, .closeTab, .search, .phoneRemote, .sendToPhone, .showQRCode, .pageMenu, .hideItems,
            .showHiddenItems, .sitePointerMode(.smartFocus), .magnifier, .siteDarkPages(.automatic),
            .siteDarkPages(nil), .find,
            .scrollToTop, .readAloud, .readerTheme(.sepia), .readerTheme(.automatic), .readerFont(.serif),
        ]
        for action in closes {
            #expect(!action.menuBehavior.keepsMenuOpen, "\(action) goes somewhere; the menu must close")
            #expect(!action.menuBehavior.remembersFocus, "\(action) must not be where the menu reopens")
        }
    }

    /// The page menu reopens on the button it remembers; an adjustment that is not one of its buttons
    /// would name one it does not have. The Play/Pause menu had such adjustments until stage 6d.
    @Test("Every adjustment is a page menu button")
    func everyAdjustmentIsOnThePageMenu() {
        let onPageMenu = PageMenuRow.allCases.flatMap { $0.actions() + $0.actions(hasHiddenItems: true) }
        let adjusts: [BrowserAction] = [
            .zoomIn, .zoomOut, .zoomReset, .toggleSiteBlocking, .reader, .siteRequestDesktop,
        ]
        for action in adjusts {
            #expect(onPageMenu.contains(action), "\(action) adjusts but is not on the page menu")
        }
    }

    @Test("Identifiers stay as the UI tests and the phone know them")
    func identifiers() {
        #expect(BrowserAction.zoomIn.identifier == "zoomIn")
        #expect(BrowserAction.tabHistory.identifier == "tabHistory")
        #expect(BrowserAction.sitePointerMode(.pointer).identifier == "sitePointerMode.pointer")
        #expect(BrowserAction.sitePointerMode(.clicksOnly).identifier == "sitePointerMode.clicksOnly")
        #expect(BrowserAction.siteDarkPages(nil).identifier == "siteDarkPages.default")
        #expect(BrowserAction.siteDarkPages(.automatic).identifier == "siteDarkPages.automatic")
        #expect(BrowserAction.readAloud.identifier == "readAloud")
        #expect(BrowserAction.magnifier.identifier == "magnifier")
        #expect(BrowserAction.readerTheme(.sepia).identifier == "readerTheme.sepia")
        #expect(BrowserAction.readerFont(.serif).identifier == "readerFont.serif")
        #expect(PageMenu.row(of: .readerFont(.system)) == .readerTheme, "a typeface is chosen in Theme's choices")
    }

    @Test("The page menu reopens on the last adjustment, in the same tab and page, for a while")
    func focusMemory() {
        var memory = MenuFocusMemory()
        #expect(memory.focus(tab: tab, page: page, at: start) == PageMenu.initialFocus)
        memory.press(.zoomOut, tab: tab, page: page, at: start)
        #expect(memory.focus(tab: tab, page: page, at: start + 10) == .zoomOut)
        // A jump within the page is the same page.
        #expect(
            memory.focus(tab: tab, page: URL(string: "https://news.example/article#comments"), at: start) == .zoomOut)
        // Another page, another tab, or later than the lifetime: Zoom again.
        #expect(
            memory.focus(tab: tab, page: URL(string: "https://news.example/other"), at: start + 10)
                == PageMenu.initialFocus)
        #expect(memory.focus(tab: UUID(), page: page, at: start + 10) == PageMenu.initialFocus)
        #expect(memory.focus(tab: tab, page: page, at: start + MenuFocusMemory.lifetime + 1) == PageMenu.initialFocus)
    }

    @Test("The menu never opens on a button with nothing to do, which would leave the focus to the system")
    func startFocus() {
        #expect(PageMenu.startFocus(remembered: .reader) { _ in true } == .reader)
        // The level back at Default; Larger pressed up to the largest zoom; Hide Reader over a feed.
        #expect(PageMenu.startFocus(remembered: .zoomReset) { $0 != .zoomReset } == .zoomIn)
        #expect(PageMenu.startFocus(remembered: .zoomIn) { $0 != .zoomIn } == .zoomOut)
        #expect(PageMenu.startFocus(remembered: .reader) { $0 != .reader } == .zoomIn)
        #expect(PageMenu.startFocus(remembered: .zoomIn) { _ in false } == .siteSettings)
    }

    @Test("Going somewhere forgets the remembered button")
    func goingSomewhereForgets() {
        var memory = MenuFocusMemory()
        memory.press(.toggleSiteBlocking, tab: tab, page: page, at: start)
        memory.press(.find, tab: tab, page: page, at: start + 1)
        #expect(memory.focus(tab: tab, page: page, at: start + 2) == PageMenu.initialFocus)
        memory.press(.siteRequestDesktop, tab: tab, page: page, at: start + 3)
        memory.press(.siteSettings, tab: tab, page: page, at: start + 4)
        #expect(memory.focus(tab: tab, page: page, at: start + 5) == PageMenu.initialFocus)
    }
}
