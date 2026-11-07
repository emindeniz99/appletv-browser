//
//  TestMode.swift
//  Browser
//
//  Launch arguments that only testing passes (docs/testing.md). Nothing in the app's own UI sets
//  them, and a normal launch has none.
//

import Foundation

enum TestMode {
    /// `-WBTestPrivate YES`: pages opened from outside (`appletvbrowser://open`) open in a new
    /// private tab, userscripts run in private tabs whatever their switch says, and
    /// `-WBPageProbe` reads private tabs too. For checks on the owner's Apple TV that must
    /// leave no history, tabs or stored values behind.
    static let privateTabs = UserDefaults.standard.bool(forKey: "WBTestPrivate")

    /// `-WBFrameProbe YES`: every frame of a normal tab (and, with `-WBTestPrivate`, of a
    /// private one) reports what it does with media to the diagnostics log (`FrameProbe` in
    /// BrowserCore), for diagnosing a site whose player will not start.
    static let frameProbe = UserDefaults.standard.bool(forKey: "WBFrameProbe")

    /// Whether Safari's Develop menu on the Mac may inspect the pages: always in a Debug build,
    /// and with `-WBInspectable YES` in a Release one.
    static var inspectable: Bool {
        #if DEBUG
            true
        #else
            UserDefaults.standard.bool(forKey: "WBInspectable")
        #endif
    }
}
