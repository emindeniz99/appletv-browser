//
//  SiteZooms.swift
//  BrowserCore
//
//  The zoom the user chose for each site, kept most recently set first so that, once the list
//  reaches its share of the defaults budget, a new site pushes out the one set longest ago.
//

import Foundation

public struct SiteZooms: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var host: String
        public var zoom: Double

        public init(host: String, zoom: Double) {
            self.host = host
            self.zoom = zoom
        }
    }

    /// Most recently set first.
    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = DefaultsBudget.trimmed(entries, to: DefaultsBudget.siteZooms)
    }

    /// The list an older build stored as a dictionary, which kept no order.
    public init(legacy: [String: Double]) {
        self.init(entries: legacy.keys.sorted().map { Entry(host: $0, zoom: legacy[$0] ?? 1) })
    }

    public func zoom(for host: String) -> Double? {
        entries.first { $0.host == host }?.zoom
    }

    /// Remembers `zoom` for `host` as the newest entry. Going back to the default zoom forgets
    /// the site. Past the budget the entries set longest ago go.
    public mutating func set(_ zoom: Double, for host: String, defaultZoom: Double) {
        entries.removeAll { $0.host == host }
        if abs(zoom - defaultZoom) >= 0.01 { entries.insert(Entry(host: host, zoom: zoom), at: 0) }
        entries = DefaultsBudget.trimmed(entries, to: DefaultsBudget.siteZooms)
    }
}

/// The page zooms the app offers: This Site's Zoom Out and Zoom In (and the menu's, and the phone
/// remote's) step through `levels`, Settings' Default Page Zoom picks from them. The page's zoom is
/// CSS `zoom` on the root, which WebKit does not clamp itself, so `range` is the app's own limit
/// (measured in docs/engine.md, Page zoom).
public enum ZoomSteps {
    public static let levels: [Double] = [
        0.25, 0.33, 0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 10.0,
    ]
    /// The smallest and largest zoom a page gets.
    public static let range = 0.25...10.0

    /// The zoom after `current` going `direction` (below 0 out, above 0 in), or nil at that end.
    /// A zoom between two steps (Fit to Width's 155%) goes to the nearest step that way, never
    /// past it.
    public static func step(from current: Double, direction: Int) -> Double? {
        direction > 0 ? levels.first { $0 > current + 0.005 } : levels.last { $0 < current - 0.005 }
    }

    /// The level closest to `zoom` (the lower one on a tie), for a saved value that is not one.
    public static func nearest(_ zoom: Double) -> Double {
        levels.min { abs($0 - zoom) < abs($1 - zoom) } ?? 1
    }

    /// `zoom` within `range`; 1 for a value that is not a number.
    public static func clamped(_ zoom: Double) -> Double {
        zoom.isFinite ? min(range.upperBound, max(range.lowerBound, zoom)) : 1
    }
}
