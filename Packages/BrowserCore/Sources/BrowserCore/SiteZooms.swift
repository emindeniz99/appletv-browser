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

/// This Site's Zoom Out and Zoom In buttons: the zooms they step through, 50% to 300%, the same
/// range the page's zoom is clamped to.
public enum ZoomSteps {
    public static let values: [Double] = [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    /// The zoom after `current` going `direction` (below 0 out, above 0 in), or nil at that end.
    /// A zoom between two steps (Fit to Width's 155%, the menu's 115%) goes to the nearest step
    /// that way, never past it.
    public static func step(from current: Double, direction: Int) -> Double? {
        direction > 0 ? values.first { $0 > current + 0.005 } : values.last { $0 < current - 0.005 }
    }
}
