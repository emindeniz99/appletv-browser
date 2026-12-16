//
//  IdleTabs.swift
//  BrowserCore
//
//  Which tabs give up their web view because nobody has looked at them for a while, besides the
//  four live engines `LiveEngines` allows. Each web view has a web content process of its own, a
//  few hundred MB for a busy page, and a page in the background keeps running (WebKit still ran a
//  timer about once a second in a web view out of the window, docs/research/2026-11-07-webkit-
//  capabilities.md, row 23), so it can keep growing. The Apple TV warned of memory with only two,
//  three and four tabs open (its log, 2026-11-07). A freed tab keeps its address, Back and Forward,
//  scroll position and picture, and loads again when it is next shown (`LiveEngines`' path).
//
//  Freeing is never worth losing what the user would notice: the tab on screen, a page loading,
//  sound or a video that goes on (Keep Playing behind another tab, or the page's media suspended
//  with the tab and playing on when it is shown), the tab whose video is in the native player or in
//  Picture in Picture (it takes the video's time back when the player closes), text the user
//  typed into the page (a reload would empty the field), and a page whose window is still open (a
//  sign-in or payment window; the page waits for what it brings back).
//

import Foundation

public enum IdleTabs {
    /// How long a tab may go unseen before its web view goes. tvOSofaBrowse keeps an inactive tab's
    /// page five minutes too. Shorter would reload tabs a viewer flips between while comparing two
    /// pages or checking something; a freed tab costs a reload when it comes back. Not a setting:
    /// nothing in the design asks for one, and the four-engine cap and memory warnings still apply.
    public static let limit: TimeInterval = 5 * 60

    /// How often to look for idle tabs: every 30 s, or more often for a shorter `limit`
    /// (`-WBIdleTabSeconds`), so a tab goes within a quarter of the limit after it is due.
    public static func checkInterval(limit: TimeInterval) -> TimeInterval {
        min(30, max(1, limit / 4))
    }

    /// What the rule needs to know about one tab.
    public struct Tab: Equatable, Sendable {
        /// The tab has a web view to give up.
        public var hasWebView: Bool
        /// The tab is the one on screen.
        public var isShown: Bool
        /// When it was last on screen, or opened if it never was.
        public var lastShown: Date
        public var isLoading: Bool
        /// Its sound goes on behind the shown tab (When You Switch Tabs > Keep Playing).
        public var playsBehind: Bool
        /// Watched or audible media was playing when the tab was left: suspended with the tab, it
        /// plays on from there when the tab is shown again.
        public var hasPlayingMedia: Bool
        /// The native player, full screen or in Picture in Picture, shows a video of this tab.
        public var holdsNativePlayer: Bool
        /// The user typed into a field of the page on screen (the app's text prompt filled it).
        public var hasTypedText: Bool
        /// A window the page opened is still open (`TabOpeners.hasOpenWindow`).
        public var hasOpenWindow: Bool

        public init(
            hasWebView: Bool, isShown: Bool, lastShown: Date, isLoading: Bool = false, playsBehind: Bool = false,
            hasPlayingMedia: Bool = false, holdsNativePlayer: Bool = false, hasTypedText: Bool = false,
            hasOpenWindow: Bool = false
        ) {
            self.hasWebView = hasWebView
            self.isShown = isShown
            self.lastShown = lastShown
            self.isLoading = isLoading
            self.playsBehind = playsBehind
            self.hasPlayingMedia = hasPlayingMedia
            self.holdsNativePlayer = holdsNativePlayer
            self.hasTypedText = hasTypedText
            self.hasOpenWindow = hasOpenWindow
        }
    }

    /// Why a tab keeps its web view.
    public enum Keep: Equatable, Sendable {
        case noWebView, shown, recentlyShown, loading, playsBehind, playingMedia, nativePlayer, typedText
        case openWindow
    }

    /// Why `tab` keeps its web view at `now`, or nil when it may give it up.
    public static func keep(_ tab: Tab, now: Date, limit: TimeInterval = limit) -> Keep? {
        if !tab.hasWebView { return .noWebView }
        if tab.isShown { return .shown }
        if now.timeIntervalSince(tab.lastShown) < limit { return .recentlyShown }
        if tab.isLoading { return .loading }
        if tab.playsBehind { return .playsBehind }
        if tab.holdsNativePlayer { return .nativePlayer }
        if tab.hasPlayingMedia { return .playingMedia }
        if tab.hasTypedText { return .typedText }
        if tab.hasOpenWindow { return .openWindow }
        return nil
    }

    /// Whether the four-engine cap (`LiveEngines`) leaves `tab`'s web view alone past the four: the
    /// native player's tab always, media playing when it was left, typed text and the opener of an
    /// open window while there is room (`LiveEngines.extra`). The cap took them until 2026-12-08
    /// (docs/bugs/2026-12-07-engine-cap-drops-kept-tabs.md). Time plays no part. A page loading
    /// and sound playing behind refuse by themselves (`BrowserTab.suspend`), and a memory warning
    /// still frees every background tab.
    public static func capKeep(_ tab: Tab) -> LiveEngineKeep {
        guard tab.hasWebView else { return .no }
        if tab.holdsNativePlayer { return .always }
        return tab.hasPlayingMedia || tab.hasTypedText || tab.hasOpenWindow ? .kept : .no
    }
}
