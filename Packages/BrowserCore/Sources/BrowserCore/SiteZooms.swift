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
