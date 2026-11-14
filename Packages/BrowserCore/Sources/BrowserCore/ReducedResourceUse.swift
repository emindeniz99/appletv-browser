//
//  ReducedResourceUse.swift
//  BrowserCore
//
//  What the browser does less of while the system prefers reduced resource usage
//  (`UIApplication.systemPrefersReducedResourceUsage`, tvOS 27; the app reads it and its change
//  notification in `SystemResources`). Each rule sits where its work starts:
//
//  - no tab snapshots (the sidebar, the menu's TABS row and Tab History keep the last ones);
//  - an extension's background page stops after `extensionIdleLimit` without a message;
//  - Let Clicks Through sweeps every `clickSweepInterval` milliseconds;
//  - a block-list refresh fetches but leaves converting and compiling new text for later
//    (`DeferredWork`), which runs once the preference ends. That holds a list just turned on
//    or added by address too, when its text must first be fetched and converted; a list the
//    app already has compiles at once, and My Filters convert when saved, as before.
//

import Foundation

public enum ReducedResourceUse {
    /// Whether the tab takes its snapshot of the page.
    public static func takesTabSnapshots(reduced: Bool) -> Bool { !reduced }

    /// How long an extension's background page may sit without a message before it stops, in
    /// seconds. Reduced, it stops at the next minute's check instead of after five minutes; a
    /// page waiting for its own answer still stays (`ExtensionBackground`).
    public static func extensionIdleLimit(reduced: Bool) -> TimeInterval { reduced ? 30 : 300 }

    /// How often Let Clicks Through's sweep runs, in milliseconds, for a page that loads now.
    /// Reduced, four times slower: a click catcher still goes, a few seconds later.
    public static func clickSweepInterval(reduced: Bool) -> Int { reduced ? 6000 : 1500 }

    /// Work held back while the preference is on, to run once when it ends.
    public struct DeferredWork: Equatable, Sendable {
        public private(set) var isWaiting = false

        public init() {}

        /// The work wants to run: true to run it now; false holds it until the preference ends.
        public mutating func wantsToRun(reduced: Bool) -> Bool {
            guard reduced else {
                isWaiting = false
                return true
            }
            isWaiting = true
            return false
        }

        /// The preference changed: true when held work should run now (once).
        public mutating func preferenceChanged(reduced: Bool) -> Bool {
            guard !reduced, isWaiting else { return false }
            isWaiting = false
            return true
        }
    }
}
