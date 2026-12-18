//
//  MenuActions.swift
//  BrowserCore
//
//  What the browser can be asked to do from the toolbar, the page menu, Share and the sidebar (and
//  the start page, the keyboard, Siri and the phone), and what each page menu button does to the
//  menu itself (owner, 2026-11-08). An adjustment (Zoom In, Reader, Block Ads) keeps the menu
//  open with focus on the button, so it can be pressed again, and the page menu reopens there;
//  anything that goes somewhere (Find, Website Settings) closes the menu and is not remembered. The
//  behaviour of every action is one switch (`menuBehavior`), so a new action cannot be added
//  without deciding it. The Play/Pause menu many of these began in went in design stage 6d.
//

import Foundation

public enum BrowserAction: Equatable, Hashable, Sendable {
    case back, forward, reload, stop, home, search, newTab, closeTab, reopenTab, tabs
    case find, scrollToTop, scrollToBottom, showQRCode
    /// Hides the layers left over the page and unlocks its scrolling, once (`ClearOverlays`).
    case clearOverlays
    case toggleBookmark, bookmarks, history, settings
    /// The Save for Later list (`SavedForLaterView`), from the sidebar.
    case savedForLater
    case reader, playVideo, sendEnter, zoomIn, zoomOut, zoomReset
    case newPrivateTab
    case toggleSiteBlocking
    /// Website Settings: every per-site choice, in a panel (`SiteSettingsView`).
    case siteSettings
    /// The page menu (DESIGN.md, The page menu), at the address field's leading end.
    case pageMenu
    /// The page menu's Hide Distracting Items (the element picker) and, once the site has hidden
    /// some, Show Hidden Items.
    case hideItems, showHiddenItems
    /// The page menu's Request Desktop Website for the site (`SiteSwitches`).
    case siteRequestDesktop
    /// The page menu's Pointer Mode: one of the three for the site (`SiteSwitches.chosen`).
    case sitePointerMode(PointerMode)
    /// The page menu's Magnifier: the lens beside the pointer, on or off (`Magnifier`).
    case magnifier
    /// The page menu's Dark: Default (nil), Off, On or Automatic for the site.
    case siteDarkPages(DarkPages?)
    /// The current tab's history as a tree (`NavigationTree`).
    case tabHistory
    /// The phone remote's pairing screen: Settings > Phone Remote > Pair a Phone, and Send to
    /// Phone with no phone connected.
    case phoneRemote
    /// The page on screen, or the link under the pointer, to the connected phones (`SendToPhone`).
    case sendToPhone
    /// The profile picker over the page (the sidebar's profile row).
    case profiles
    /// A row the page offers at the top of the page menu (`PageOffer`).
    case offer(PageOffer)
    /// The page menu's Read Aloud, while Reader shows: starts reading the article, or pauses or
    /// resumes it (`ReadAloudPress` for Play/Pause).
    case readAloud
    /// The page menu's Theme, in Dark's place while Reader shows: one of Reader's looks.
    case readerTheme(ReaderTheme)
    /// Reader's typeface, listed under the looks in Theme's choices (C49).
    case readerFont(ReaderFont)

    /// A stable name for UI tests and the phone's screen list (the page menu's `page.<name>`).
    public var identifier: String {
        switch self {
        case .sitePointerMode(let mode): "sitePointerMode.\(mode)"
        case .siteDarkPages(let choice): "siteDarkPages.\(choice?.rawValue ?? "default")"
        case .offer(let offer): offer.identifier
        case .readerTheme(let theme): "readerTheme.\(theme.rawValue)"
        case .readerFont(let font): "readerFont.\(font.rawValue)"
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
        case .zoomIn, .zoomOut, .zoomReset, .toggleSiteBlocking, .reader, .siteRequestDesktop:
            .adjusts
        case .back, .forward, .reload, .stop, .home, .search, .newTab, .closeTab, .reopenTab, .tabs, .find,
            .scrollToTop, .scrollToBottom, .showQRCode, .clearOverlays, .toggleBookmark, .bookmarks, .history,
            .savedForLater, .settings, .playVideo, .sendEnter, .newPrivateTab, .siteSettings, .tabHistory, .phoneRemote,
            .sendToPhone, .profiles, .pageMenu, .hideItems, .showHiddenItems, .sitePointerMode, .magnifier,
            .siteDarkPages,
            .offer, .readAloud,
            .readerTheme, .readerFont:
            .closes
        }
    }
}

/// Where the page menu puts focus when it opens (DESIGN.md, The page menu): on the last button
/// pressed there, when that button adjusts the page (`MenuBehavior.remembersFocus`), it was
/// pressed in the same tab on the same page, and at most `lifetime` ago; otherwise on Zoom
/// (`PageMenu.initialFocus`). A press of a button that goes somewhere forgets it, so the menu
/// opens fresh after Find or Website Settings. Every adjustment is one of the page menu's buttons
/// (`MenuActionsTests`), so the button it remembers is always there.
public struct MenuFocusMemory: Equatable, Sendable {
    /// Long enough to read a page between two presses of Zoom In, short enough that the menu
    /// opens on Zoom again after a while away.
    public static let lifetime: TimeInterval = MotionToken.pageMenuMemory.value

    private var action: BrowserAction?
    private var tab: UUID?
    private var page: String?
    private var pressed: Date?

    public init() {}

    /// A button of the page menu was pressed.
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

    /// The button to focus when the page menu opens.
    public func focus(tab: UUID, page: URL?, at now: Date) -> BrowserAction {
        guard let action, let pressed, self.tab == tab, self.page == Self.key(page),
            now.timeIntervalSince(pressed) <= Self.lifetime, now >= pressed
        else { return PageMenu.initialFocus }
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
