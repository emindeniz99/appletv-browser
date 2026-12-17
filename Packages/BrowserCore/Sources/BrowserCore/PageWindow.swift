//
//  PageWindow.swift
//  BrowserCore
//
//  How a window the pop-up rules let a page open is opened, and what a window's `window.close()`
//  does (docs/engine.md, New windows). A sign-in or payment page opened with `window.open` hands
//  its result back through `window.opener` (`postMessage`) and then closes itself; that needs the
//  web view WebKit asks the UI delegate for, made from the configuration WebKit passes, so WebKit
//  links it to its opener. Until 2026-12-17 every window was a tab that loaded the address itself:
//  `window.open` returned null, the window had no `window.opener`, and such a sign-in stalled.
//  Firefox for iOS and DuckDuckGo's browser return a web view the same way (ideas only,
//  docs/research/2026-12-17-popup-windows.md).
//

import Foundation

public enum PageWindow {
    /// How a window the pop-up rules allowed opens.
    public enum Opening: Equatable, Sendable {
        /// The web view WebKit asked for, in a new tab shown at once: `window.open` returns the
        /// window, and the window's page has `window.opener`. WebKit loads the page into it.
        case window
        /// A new tab that loads `url` itself, with no opener; in the background when no click
        /// asked for it (This Site > Pop-ups > Allow).
        case tab(URL, inBackground: Bool)
        /// This tab loads `url` (Settings > Open Pop-ups in New Tabs off).
        case sameTab(URL)
        /// Nothing: a blank window that cannot open as anything but a window.
        case nothing
    }

    /// Whether a request for a window to `url` reaches the pop-up rules at all: a web address, or
    /// a blank window (`window.open()` or `window.open('')`, which a sign-in script often fills
    /// or sends somewhere once it knows where). Anything else (`data:`, `javascript:`, an app's
    /// address) opens nothing, as before.
    public static func isOpenable(_ url: URL?) -> Bool {
        isBlank(url) || isWeb(url)
    }

    /// `window.open()` and `window.open('')`: WebKit asks with no address, an empty one or
    /// `about:blank`.
    public static func isBlank(_ url: URL?) -> Bool {
        guard let url else { return true }
        let text = url.absoluteString.lowercased()
        return text.isEmpty || text == "about:blank"
    }

    /// The address the pop-up rules judge a window by: a blank window counts as `about:blank`,
    /// which is never a clicked link's own address.
    public static func ruleAddress(_ url: URL?) -> URL {
        if let url, !isBlank(url) { return url }
        return blank
    }

    /// `about:blank`, which always parses; the fallback is never used.
    private static let blank = URL(string: "about:blank") ?? URL(fileURLWithPath: "/")

    /// How a window the pop-up rules allowed opens. `scripted`: the page's `window.open`, not a
    /// `target=_blank` link or form, which other browsers open without an opener (`noopener`) and
    /// which keep opening as a tab of their own. `inBackground`: no click asked for it (This Site >
    /// Pop-ups > Allow): such a window stays an address that loads when its tab is shown, so a
    /// page that opens itself again cannot fill the TV's memory with pages. `inNewTab`: Settings >
    /// Open Pop-ups in New Tabs.
    public static func opening(_ url: URL?, scripted: Bool, inBackground: Bool, inNewTab: Bool) -> Opening {
        if scripted, inNewTab, !inBackground { return .window }
        guard let url, isWeb(url) else { return .nothing }
        return inNewTab ? .tab(url, inBackground: inBackground) : .sameTab(url)
    }

    private static func isWeb(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// What a page's `window.close()` does. WebKit asks only when the page may close: a window a
    /// page opened, or a page with one entry in its history.
    public enum Close: Equatable, Sendable {
        /// Nothing: the tab was not opened as a page's window. A page in a tab the user opened,
        /// with one entry in its history, could otherwise close it.
        case ignore
        /// The window's tab closes; another tab is on screen and stays there.
        case close
        /// The window's tab is on screen: it closes and its opener shows, as Back on its first
        /// page does.
        case closeShowingOpener
        /// The window's tab is on screen and its opener has closed: it closes and the tab used
        /// before it shows.
        case closeShowingPrevious
    }

    /// - Parameters:
    ///   - isWindow: the tab's web view is the one WebKit asked for (`Opening.window`). One the
    ///     tab made itself later (after an idle tab or a memory warning freed the first) is not.
    ///   - isShown: the tab is on screen.
    ///   - hasOpener: the tab that opened it is still open.
    public static func close(isWindow: Bool, isShown: Bool, hasOpener: Bool) -> Close {
        guard isWindow else { return .ignore }
        guard isShown else { return .close }
        return hasOpener ? .closeShowingOpener : .closeShowingPrevious
    }
}
