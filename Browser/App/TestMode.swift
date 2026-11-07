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

    /// `-WBLocalOnly YES`: pages, frames and userscript requests reach only this machine
    /// (loopback addresses and `localhost`). The monkey test passes it so random presses never
    /// open a real site (docs/testing.md#monkey-test).
    static let localOnly = UserDefaults.standard.bool(forKey: "WBLocalOnly")

    /// Whether `url` may load under `-WBLocalOnly`: always without it; with it, only loopback
    /// hosts and the app's own schemes (`about:`, `data:`, `blob:` have no host).
    static func allows(_ url: URL?) -> Bool {
        guard localOnly, let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return true
        }
        let host = (url.host() ?? "").lowercased()
        return host == "localhost" || host == "::1" || host == "[::1]" || host.hasPrefix("127.")
    }
}
