//
//  CrashRecovery.swift
//  BrowserCore
//
//  What a tab does when its web content process ends (on Apple TV, often for memory). Reloading
//  every time looped forever on a page that crashes as it loads. The visible tab reloads twice in
//  a burst of endings; the next ending of that burst leaves the page stopped until the user asks
//  for it again. A burst ends after a minute with no ending (the idea is tvOSofaBrowse's). Over
//  ten minutes the tab reloads a page by itself at most five times, so a page that ends a little
//  over a minute after each reload stops too, instead of reloading for good. A tab in the
//  background lets go of its web view and loads again when it is next shown.
//

import Foundation

public enum CrashRecovery {
    /// Automatic reloads in one burst of endings. One was too few: a page whose process ended
    /// once more during its reload, for a reason that did not come back, stayed stopped.
    public static let reloadsPerBurst = 2
    /// A burst ends when the page has gone this long without its process ending.
    public static let quietToRearm: TimeInterval = 60
    /// Automatic reloads of one page in `longWindow`, whatever the bursts. The currency page of
    /// docs/bugs/2026-11-07-page-process-keeps-ending.md ends every one to two minutes; with
    /// bursts alone, an ending just past `quietToRearm` would start a new burst every time and
    /// reload for good. Five in ten minutes stops a page that ends every minute at its sixth
    /// ending, while a page that lasts two minutes or more each time goes on coming back where
    /// it was.
    public static let maxReloadsInWindow = 5
    public static let longWindow: TimeInterval = 10 * 60

    public enum Action: Equatable, Sendable {
        /// Reload the page now.
        case reload
        /// Leave the page stopped, with a way to reload it by hand.
        case showStopped
        /// Drop the web view; the page loads again when the tab is shown.
        case suspend
    }

    /// One tab's endings and the reloads they got, for one page at a time: an ending on another
    /// page (the fragment aside) starts from nothing. A reload by hand changes nothing here, so a
    /// page that keeps ending stops again at once.
    public struct Budget: Equatable, Sendable {
        private var page: String?
        private var lastEnding: Date?
        private var burstReloads = 0
        /// When each automatic reload in `longWindow` happened, oldest first.
        private var reloads: [Date] = []

        public init() {}

        /// The process of the tab's page `page` ended at `now`. Only a visible tab's endings
        /// count: a background tab reloads nothing by itself.
        public mutating func ending(isVisible: Bool, page: URL?, at now: Date) -> Action {
            guard isVisible else { return .suspend }
            let key = page.map(Self.key)
            if key != self.page {
                self = Budget()
                self.page = key
            }
            if let lastEnding, now.timeIntervalSince(lastEnding) >= CrashRecovery.quietToRearm { burstReloads = 0 }
            lastEnding = now
            reloads.removeAll { now.timeIntervalSince($0) >= CrashRecovery.longWindow }
            guard burstReloads < CrashRecovery.reloadsPerBurst, reloads.count < CrashRecovery.maxReloadsInWindow
            else { return .showStopped }
            burstReloads += 1
            reloads.append(now)
            return .reload
        }

        private static func key(_ url: URL) -> String {
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            parts?.fragment = nil
            return (parts?.url ?? url).normalizedForComparison
        }
    }

    /// Why the process ended, as WebKit's private delegate call says (`_WKProcessTerminationReason`),
    /// for the diagnostics log: a page killed for memory needs a different fix from one that
    /// crashed. The public call says nothing about it.
    public enum Reason: Int, Equatable, Sendable {
        case exceededMemoryLimit = 0
        case exceededCPULimit = 1
        case requestedByClient = 2
        case crash = 3

        /// For the log line: "memory limit", "CPU limit", "ended by the app", "crash"; an unknown
        /// value is named by its number.
        public static func describe(_ raw: Int) -> String {
            switch Reason(rawValue: raw) {
            case .exceededMemoryLimit: "memory limit"
            case .exceededCPULimit: "CPU limit"
            case .requestedByClient: "ended by the app"
            case .crash: "crash"
            case nil: "reason \(raw)"
            }
        }
    }
}
