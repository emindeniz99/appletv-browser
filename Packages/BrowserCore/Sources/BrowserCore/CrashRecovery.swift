//
//  CrashRecovery.swift
//  BrowserCore
//
//  What a tab does when its web content process ends (on Apple TV, often for memory). Reloading
//  every time looped forever on a page that crashes as it loads. The visible tab reloads once;
//  a second crash soon after leaves the page stopped until the user asks for it again. A tab in
//  the background lets go of its web view and loads again when it is next shown.
//

import Foundation

public enum CrashRecovery {
    /// A crash within this long of the last automatic reload does not reload again.
    public static let autoReloadWindow: TimeInterval = 30

    public enum Action: Equatable, Sendable {
        /// Reload the page now.
        case reload
        /// Leave the page stopped, with a way to reload it by hand.
        case showStopped
        /// Drop the web view; the page loads again when the tab is shown.
        case suspend
    }

    public static func action(isVisible: Bool, lastAutoReload: Date?, now: Date) -> Action {
        guard isVisible else { return .suspend }
        if let lastAutoReload, now.timeIntervalSince(lastAutoReload) < autoReloadWindow { return .showStopped }
        return .reload
    }
}
