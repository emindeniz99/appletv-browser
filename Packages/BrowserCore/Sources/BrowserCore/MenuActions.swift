//
//  MenuActions.swift
//  BrowserCore
//
//  What the browser can be asked to do from the Play/Pause menu (and the start page, the
//  keyboard, Siri and the phone), and what each menu button does to the menu itself (owner,
//  2026-11-08). An adjustment (Zoom In, Dark, Reader, a This Site switch) keeps the menu open with
//  focus on the button, so it can be pressed again, and the menu reopens there; anything that
//  goes somewhere (Home, Bookmarks, Settings) closes the menu and is not remembered. The behaviour
//  of every action is one switch (`menuBehavior`), so a new action cannot be added without
//  deciding it.
//

import Foundation

public enum BrowserAction: Equatable, Hashable, Sendable {
    case back, forward, reload, stop, home, search, newTab, closeTab, reopenTab, tabs
    case find, toggleDarkPages, scrollToTop, scrollToBottom, showQRCode
    /// Hides the layers left over the page and unlocks its scrolling, once (`ClearOverlays`).
    case clearOverlays
    case toggleBookmark, bookmarks, history, settings
    case reader, playVideo, sendEnter, zoomIn, zoomOut, zoomReset
    case toggleMode, toggleMobile, newPrivateTab, controls
    case nextTab, previousTab
    case toggleSiteBlocking
    /// "This Site": the per-site switches (`SiteSettingsView`).
    case siteSettings
    /// THIS SITE in the menu: the next Request As, Pop-ups choice; Autoplay, JavaScript and Site's
    /// Player (`FullScreenPlayer`) on or off (`SiteSwitches`).
    case siteRequestAs, sitePopups, siteAutoplay, siteJavaScript, siteFullScreen
    /// The current tab's history as a tree (`NavigationTree`).
    case tabHistory
    case selectTab(UUID)
    /// The phone remote's pairing screen.
    case phoneRemote
    /// The page on screen, or the link under the pointer, to the connected phones (`SendToPhone`).
    case sendToPhone
    /// The profile picker over the page (the avatar in the menu's header).
    case profiles

    /// A stable name for UI tests and the phone's screen list (`menu.<name>`).
    public var identifier: String {
        switch self {
        case .selectTab: "selectTab"
        default: String(describing: self)
        }
    }
}

/// What pressing a menu button does to the menu.
public struct MenuBehavior: Equatable, Sendable {
    /// The menu stays on screen after the press, with focus on the button.
    public var keepsMenuOpen: Bool
    /// The menu reopens on this button (`MenuFocusMemory`).
    public var remembersFocus: Bool

    public init(keepsMenuOpen: Bool, remembersFocus: Bool) {
        self.keepsMenuOpen = keepsMenuOpen
        self.remembersFocus = remembersFocus
    }

    /// Goes somewhere or does something once: the menu closes and forgets the button.
    public static let closes = MenuBehavior(keepsMenuOpen: false, remembersFocus: false)
    /// Changes the page and may be pressed again: the menu stays, and reopens there.
    public static let adjusts = MenuBehavior(keepsMenuOpen: true, remembersFocus: true)
}

extension BrowserAction {
    /// The table: every action's behaviour as a menu button.
    public var menuBehavior: MenuBehavior {
        switch self {
        case .zoomIn, .zoomOut, .zoomReset, .toggleDarkPages, .toggleSiteBlocking, .reader, .toggleMobile,
            .toggleMode, .siteRequestAs, .sitePopups, .siteAutoplay, .siteJavaScript, .siteFullScreen:
            .adjusts
        case .back, .forward, .reload, .stop, .home, .search, .newTab, .closeTab, .reopenTab, .tabs, .find,
            .scrollToTop, .scrollToBottom, .showQRCode, .clearOverlays, .toggleBookmark, .bookmarks, .history,
            .settings, .playVideo, .sendEnter, .newPrivateTab, .controls, .nextTab, .previousTab, .siteSettings,
            .tabHistory, .selectTab, .phoneRemote, .sendToPhone, .profiles:
            .closes
        }
    }
}

/// Where the menu puts focus when it opens: on the last button pressed, when that button
/// remembers focus, it was pressed in the same tab on the same page, and at most `lifetime`
/// ago; otherwise on the address bar, as before. A press of a button that does not remember
/// focus forgets it, so the menu opens fresh after going somewhere.
public struct MenuFocusMemory: Equatable, Sendable {
    /// Long enough to read a page between two presses of Zoom In, short enough that the menu
    /// opens at the address bar again after a while away.
    public static let lifetime: TimeInterval = 300

    private var action: BrowserAction?
    private var tab: UUID?
    private var page: String?
    private var pressed: Date?

    public init() {}

    public mutating func press(_ action: BrowserAction, tab: UUID, page: URL?, at now: Date) {
        guard action.menuBehavior.remembersFocus else {
            self = MenuFocusMemory()
            return
        }
        self.action = action
        self.tab = tab
        self.page = Self.key(page)
        pressed = now
    }

    /// The button to focus when the menu opens, or nil for the address bar.
    public func focus(tab: UUID, page: URL?, at now: Date) -> BrowserAction? {
        guard let action, let pressed, self.tab == tab, self.page == Self.key(page),
            now.timeIntervalSince(pressed) <= Self.lifetime, now >= pressed
        else { return nil }
        return action
    }

    /// The page without its fragment: a jump within the page is the same page.
    private static func key(_ url: URL?) -> String {
        guard let url else { return "" }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return parts?.string ?? url.absoluteString
    }
}

/// How a menu section's buttons are laid out in rows.
public enum MenuRows {
    /// The most buttons one row holds inside the screen (`testMenuRowsFitTheScreen`).
    public static let maxPerRow = 8

    /// `count` buttons in as few rows as hold them, each row at most `maxPerRow`, the rows as
    /// even as they can be and longer ones first: nine buttons are five and four, not eight and
    /// one.
    public static func split(_ count: Int, maxPerRow: Int = maxPerRow) -> [Range<Int>] {
        guard count > 0, maxPerRow > 0 else { return [] }
        let rows = (count + maxPerRow - 1) / maxPerRow
        let base = count / rows
        let longer = count % rows
        var ranges: [Range<Int>] = []
        var start = 0
        for row in 0..<rows {
            let length = base + (row < longer ? 1 : 0)
            ranges.append(start..<(start + length))
            start += length
        }
        return ranges
    }
}
