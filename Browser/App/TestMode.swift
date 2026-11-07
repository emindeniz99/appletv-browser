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
}
