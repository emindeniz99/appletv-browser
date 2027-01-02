//
//  PagePixels.swift
//  BrowserCore
//
//  How many pixels a tab draws a point of its page with. The screen's own number, two on a 4K TV,
//  until the page's process ends for memory on screen; then one, for that site in that tab, so that the page
//  that comes back holds less (docs/research/2027-01-01-fewer-pixels.md). Kept in memory only: a new launch
//  draws every page sharp again.
//

import Foundation

public struct PagePixels: Equatable, Sendable {
    /// The site (registrable domain, or the host where there is none) whose page ran out of memory.
    private var site: String?

    public init() {}

    /// An ending this soon after the app came to the front happened while it was away: the app is
    /// suspended there and hears of it as it returns.
    public static let returnGrace: TimeInterval = 3

    /// The process of `page` ended, for WebKit's `reason` (`CrashRecovery.Reason`, nil where it says
    /// none), when the page had been on screen with the app in front for `shownFor` seconds; nil for a
    /// tab in the background and while the app is away.
    ///
    /// Only the CPU limit and the app's own ending are known not to be about memory: a page tvOS ended at
    /// its limit arrives as a crash, with nothing that tells it from a real one. What tvOS ends where
    /// nobody looks it ends to make room for something else, which says nothing of this page. Taken for
    /// memory, it drew the page softer for no reason until the tab opened another site. Wrong the other
    /// way, a page that did run out there, the page comes back sharp and may end once more, on screen,
    /// and that ending counts.
    public mutating func ended(on page: URL?, reason: Int?, shownFor: TimeInterval?) {
        guard let shownFor, shownFor >= Self.returnGrace else { return }
        switch reason.flatMap(CrashRecovery.Reason.init) {
        case .exceededCPULimit, .requestedByClient: return
        case .exceededMemoryLimit, .crash, nil: site = RedirectGuard.site(of: page) ?? site
        }
    }

    /// The pixels for each point of `page`: 1, or nil for the screen's own.
    public func perPoint(of page: URL?) -> Double? {
        site != nil && RedirectGuard.site(of: page) == site ? 1 : nil
    }

    /// `page` is on screen: another site's page ends it for the tab.
    public mutating func opened(_ page: URL?) {
        if perPoint(of: page) == nil { site = nil }
    }
}
