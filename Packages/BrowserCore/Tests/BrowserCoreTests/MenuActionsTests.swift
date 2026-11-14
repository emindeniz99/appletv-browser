import BrowserCore
import Foundation
import Testing

/// The owner presses Zoom In several times in a row and wants the menu to stay, with focus on the
/// button; Home, Bookmarks and the like go somewhere, so the menu closes and must not reopen there.
@Suite struct MenuActionsTests {
    private let tab = UUID()
    private let page = URL(string: "https://news.example/article")
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Adjustments keep the menu open and are remembered; going somewhere closes it and is not")
    func table() {
        let adjusts: [BrowserAction] = [
            .zoomIn, .zoomOut, .zoomReset, .toggleDarkPages, .toggleSiteBlocking, .reader, .toggleMobile,
            .toggleMode, .siteRequestAs, .sitePopups, .siteAutoplay, .siteJavaScript, .siteFullScreen,
            .siteRequestDesktop,
        ]
        for action in adjusts {
            #expect(action.menuBehavior == .adjusts, "\(action) must keep the menu open on itself")
        }
        let closes: [BrowserAction] = [
            .home, .back, .forward, .bookmarks, .history, .tabHistory, .newTab, .newPrivateTab, .settings, .controls,
            .siteSettings, .tabs, .closeTab, .search, .selectTab(UUID()), .phoneRemote, .sendToPhone, .showQRCode,
            .pageMenu, .hideItems, .showHiddenItems, .sitePointerMode(.smartFocus), .find, .scrollToTop,
        ]
        for action in closes {
            #expect(!action.menuBehavior.keepsMenuOpen, "\(action) goes somewhere; the menu must close")
            #expect(!action.menuBehavior.remembersFocus, "\(action) must not be where the menu reopens")
        }
    }

    @Test("Identifiers stay as the UI tests and the phone know them")
    func identifiers() {
        #expect(BrowserAction.zoomIn.identifier == "zoomIn")
        #expect(BrowserAction.selectTab(UUID()).identifier == "selectTab")
        #expect(BrowserAction.tabHistory.identifier == "tabHistory")
        #expect(BrowserAction.sitePointerMode(.pointer).identifier == "sitePointerMode.pointer")
        #expect(BrowserAction.sitePointerMode(.clicksOnly).identifier == "sitePointerMode.clicksOnly")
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

    @Test("Going somewhere forgets the remembered button")
    func goingSomewhereForgets() {
        var memory = MenuFocusMemory()
        memory.press(.toggleDarkPages, tab: tab, page: page, at: start)
        memory.press(.find, tab: tab, page: page, at: start + 1)
        #expect(memory.focus(tab: tab, page: page, at: start + 2) == PageMenu.initialFocus)
        memory.press(.siteRequestDesktop, tab: tab, page: page, at: start + 3)
        memory.press(.siteSettings, tab: tab, page: page, at: start + 4)
        #expect(memory.focus(tab: tab, page: page, at: start + 5) == PageMenu.initialFocus)
    }

    @Test("Only the page menu remembers: an adjustment the page menu does not have is not where it opens")
    func narrowedToThePageMenu() {
        var memory = MenuFocusMemory()
        // The Play/Pause menu's own adjustments: they would name a button the page menu lacks.
        for action: BrowserAction in [.toggleMode, .toggleMobile, .siteRequestAs, .sitePopups, .siteFullScreen] {
            memory.press(.zoomIn, tab: tab, page: page, at: start)
            memory.press(action, tab: tab, page: page, at: start + 1)
            #expect(memory.focus(tab: tab, page: page, at: start + 2) == PageMenu.initialFocus, "\(action)")
        }
    }

    @Test("A section wraps onto even rows of at most eight")
    func rows() {
        #expect(MenuRows.split(8) == [0..<8])
        #expect(MenuRows.split(9) == [0..<5, 5..<9])
        #expect(MenuRows.split(17) == [0..<6, 6..<12, 12..<17])
        #expect(MenuRows.split(0).isEmpty)
        for count in 1...40 {
            let rows = MenuRows.split(count)
            #expect(rows.allSatisfy { $0.count <= MenuRows.maxPerRow && !$0.isEmpty })
            #expect(rows.map(\.count).reduce(0, +) == count)
            #expect(rows.count == (count + 7) / 8)
        }
    }
}
