//
//  TeachingHints.swift
//  BrowserCore
//
//  The one-time hints (DESIGN.md, Teaching): each is a 6 s toast, shown once per profile the first
//  time its screen opens. Apart from the install's one short guide to the remote
//  (`FirstLaunchGuide`), a hold is taught where it applies. This type only decides whether a hint
//  is due; the app keeps the names it has shown in the profile's defaults.
//

import Foundation

public enum TeachingHint: String, CaseIterable, Sendable {
    /// "Hold Select to close a tab": the first time All Tabs opens.
    case holdToCloseInAllTabs
    /// The same words, again the first time the sidebar opens (stage 6).
    case holdToCloseInSidebar
    /// "Press and hold a bookmark for more options": the first time Bookmarks opens, not every time
    /// (design check of stage 4).
    case holdForBookmarkOptions
    /// "Press Play/Pause for the toolbar": the first page that finishes loading (stage 6d, in place
    /// of the Remote Controls Guide a new profile used to open on).
    case playPauseForToolbar
    /// "To leave this site at once, hold Select on Back in the toolbar, then Leave This Site":
    /// the first Back that walks a site's own pages with more of them behind it (`LeaveSiteHint`).
    case leaveSiteFromTabHistory
}

/// When the Leave This Site hint may show (C9): a Back that stays on the site while the step would
/// save at least two more (`NavigationTree.siteExit` took `minimumBacks` or more before it), where
/// the toast cannot be mistaken for the page's own. Not in Guest or behind the profile lock, as
/// `FirstPageHint`.
public enum LeaveSiteHint {
    public static let minimumBacks = 3

    public static func mayShow(backsToLeave: Int?, isGuest: Bool, isLocked: Bool) -> Bool {
        guard let backsToLeave else { return false }
        return backsToLeave >= minimumBacks && !isGuest && !isLocked
    }
}

/// When "Press Play/Pause for the toolbar" may show: over a web page that has just loaded, with
/// nothing covering it, in a profile that still shows first-run hints. Not in Guest, whose settings
/// start from the defaults at every launch and would teach it every time, and not behind the
/// profile lock. The hint is taken (`SeenHints`) only when it shows, so a load under a screen
/// leaves it for the next one.
public enum FirstPageHint {
    public static func mayShow(
        isWebPage: Bool, isCovered: Bool, hintsOn: Bool, isGuest: Bool, isLocked: Bool
    ) -> Bool {
        isWebPage && !isCovered && hintsOn && !isGuest && !isLocked
    }
}

public struct SeenHints: Equatable, Sendable {
    private var names: Set<String>

    /// `stored` is what `stored` returned earlier; nil or a list this build cannot read starts empty.
    public init(stored: [String]? = nil) {
        names = Set(stored ?? [])
    }

    /// True the first time it is asked for `hint` with the profile's hints on, and marks it shown;
    /// false every time after. With hints off (Settings' `settings.showHints`, which the UI tests and
    /// the README screenshots turn off) no hint is due and none is marked, so turning them on later
    /// still teaches each one. Every hint asks here, so none can ignore the setting: only the
    /// first page's hint read it until 2026-11-16, and the sidebar's showed in the screenshots.
    public mutating func takeFirstTime(_ hint: TeachingHint, hintsOn: Bool) -> Bool {
        guard hintsOn else { return false }
        return names.insert(hint.rawValue).inserted
    }

    /// What to keep in the defaults, in a stable order.
    public var stored: [String] { names.sorted() }
}
