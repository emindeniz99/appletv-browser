//
//  PrivacyCover.swift
//  BrowserCore
//
//  When the app goes inactive (the app switcher, the Home screen), tvOS shows the app's last
//  frame on its card. With private content on screen the app covers itself first. "On screen"
//  is more than the shown tab: the native player keeps playing a private tab's video over any
//  tab, and the screens over the page show other tabs' snapshots and titles.
//

public enum PrivacyCover {
    /// What the app shows when it goes inactive.
    public struct Screen: Equatable, Sendable {
        /// The shown tab is private (its page, the page full screen, its start page).
        public var shownTabIsPrivate: Bool
        /// The native player is open, full screen or in Picture in Picture, for a private tab.
        public var playerTabIsPrivate: Bool
        /// A screen is presented over the page (the menu, All Tabs, a panel).
        public var hasScreenOverPage: Bool
        /// Any tab is private.
        public var hasPrivateTabs: Bool
        /// The active profile has a PIN (or is Guest): whatever is on screen is that person's,
        /// and the app switcher's card must not show it while the profile may lock.
        public var profileIsLocked: Bool

        public init(
            shownTabIsPrivate: Bool, playerTabIsPrivate: Bool, hasScreenOverPage: Bool, hasPrivateTabs: Bool,
            profileIsLocked: Bool = false
        ) {
            self.shownTabIsPrivate = shownTabIsPrivate
            self.playerTabIsPrivate = playerTabIsPrivate
            self.hasScreenOverPage = hasScreenOverPage
            self.hasPrivateTabs = hasPrivateTabs
            self.profileIsLocked = profileIsLocked
        }
    }

    /// Whether the app must cover itself. A screen over the page counts while any tab is private:
    /// the menu's tab thumbnails and All Tabs show private tabs' snapshots and titles over a
    /// normal tab, and covering the rest of the screens too is cheaper than telling them apart.
    public static func isNeeded(_ screen: Screen) -> Bool {
        screen.profileIsLocked || screen.shownTabIsPrivate || screen.playerTabIsPrivate
            || (screen.hasScreenOverPage && screen.hasPrivateTabs)
    }
}
