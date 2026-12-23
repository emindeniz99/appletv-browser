//
//  CleanedClicks.swift
//  BrowserCore
//
//  Ends the loop a page and the removal of tracking parameters could make. A page that wants a
//  parameter in its address can click a link to itself with it from a script, and WebKit reports
//  that click as the user's (docs/engine.md, Automatic redirects). Cleaned, the link opens the same
//  page again, whose script clicks again. So a link that would open an address a cleaned link just
//  opened loads as it is written.
//

import Foundation

public struct CleanedClicks: Sendable {
    /// A page that clicks by itself does so well within this; a person seldom opens one link twice
    /// in it, and then only gets the link as the site wrote it.
    public static let window: TimeInterval = 10

    private var opened: [URL: Date] = [:]

    public init() {}

    /// Whether a clicked link may load as `cleaned`. The first time within `window` it may, and is
    /// remembered.
    public mutating func mayClean(to cleaned: URL, at now: Date) -> Bool {
        opened = opened.filter { now.timeIntervalSince($0.value) < Self.window }
        guard opened[cleaned] == nil else { return false }
        opened[cleaned] = now
        return true
    }
}
