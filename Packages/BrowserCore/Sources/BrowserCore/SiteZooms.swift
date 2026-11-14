//
//  SiteZooms.swift
//  BrowserCore
//
//  The zoom each site keeps (the owner's, or the automatic fit's), most recently set first so
//  that, once the list reaches its share of the defaults budget, a new site pushes out the one
//  set longest ago.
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

    /// Remembers `zoom` for `host` as the newest entry; nil is Default, which forgets the site.
    /// A zoom at Default Page Zoom's level is kept too: the owner chose it, and a site with no
    /// zoom of its own gets the automatic fit (`FitToWidth.afterLoad`). Past the budget the
    /// entries set longest ago go.
    public mutating func set(_ zoom: Double?, for host: String) {
        entries.removeAll { $0.host == host }
        if let zoom { entries.insert(Entry(host: host, zoom: zoom), at: 0) }
        entries = DefaultsBudget.trimmed(entries, to: DefaultsBudget.siteZooms)
    }
}

/// The page zooms the app offers: This Site's Zoom Out and Zoom In (and the menu's, and the phone
/// remote's) step through `levels`, Settings' Default Page Zoom picks from them. Neither WebKit's
/// view scale nor CSS `zoom` is clamped by WebKit itself, so `range` is the app's own limit
/// (measured in docs/engine.md, Page zoom).
public enum ZoomSteps {
    public static let levels: [Double] = [
        0.25, 0.33, 0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.2, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0,
        10.0,
    ]
    /// The smallest and largest zoom a page gets.
    public static let range = 0.25...10.0
    /// Default Page Zoom until a profile picks another (owner, 2026-11-14; DESIGN.md, `zoom`):
    /// text sized for three metres.
    public static let defaultPageZoom = 1.75

    /// The Default Page Zoom a profile's settings hold: `stored` (a number, or the string a
    /// launch argument gives) at the nearest level, or `defaultPageZoom` when the profile never
    /// set one or the value cannot be read.
    public static func defaultPageZoom(stored: Any?) -> Double {
        let value: Double? =
            switch stored {
            case let number as NSNumber: number.doubleValue
            case let text as String: Double(text)
            default: nil
            }
        guard let value, value.isFinite, value > 0 else { return defaultPageZoom }
        return nearest(value)
    }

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

/// How a page zoom is drawn (docs/engine.md, Page zoom).
///
/// - `reflow`: WebKit's view scale (`-[WKWebView _setViewScale:]`, private). The page lays out
///   for a viewport `zoom` times narrower, so its media queries and `innerWidth` see that width
///   and a responsive page switches to its tablet or phone layout; WebKit then draws it at `zoom`
///   through the scroll view's zoom scale, re-rendered sharp. At 200% on a 1920-point screen the
///   page is 960 CSS pixels wide and nothing overflows that would not at 960.
/// - `scale`: CSS `zoom` on the root element, the fallback for a WebKit without the view scale.
///   Media queries and `innerWidth` keep the screen's width, so a page keeps its desktop layout
///   squeezed into a narrower box, and fixed-width parts overflow sideways.
public enum ZoomStyle: Sendable, Equatable {
    case reflow
    case scale

    /// `reflow` where this WebKit has the view scale, unless testing asks for `scale`.
    public static func style(hasViewScale: Bool, forceScale: Bool = false) -> ZoomStyle {
        hasViewScale && !forceScale ? .reflow : .scale
    }

    /// What the engine gets for `zoom`: WebKit's view scale and the root's CSS zoom. Exactly one
    /// of them carries the zoom; the other stays 1, so the two never multiply.
    public func parts(of zoom: Double) -> (viewScale: Double, cssZoom: Double) {
        let zoom = ZoomSteps.clamped(zoom)
        return self == .reflow ? (zoom, 1) : (1, zoom)
    }

    /// The viewport width the page's media queries and `innerWidth` see, in CSS pixels, on a
    /// screen `screenWidth` points wide (one CSS pixel per point at zoom 1).
    public func layoutWidth(screenWidth: Double, zoom: Double) -> Double {
        self == .reflow ? screenWidth / ZoomSteps.clamped(zoom) : screenWidth
    }
}
