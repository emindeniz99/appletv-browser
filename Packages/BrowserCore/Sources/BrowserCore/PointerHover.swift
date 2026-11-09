//
//  PointerHover.swift
//  BrowserCore
//
//  Hover (docs/engine.md, Hover). The pointer is a picture the browser draws over the web view,
//  so WebKit never learns where it is and pages get no hover: CSS `:hover` menus, `mouseenter`
//  menus, tooltips and players that show their controls on `mousemove` stay shut. On tvOS 27
//  WebKit can be told: `-[WKWebView _performInteraction:completionHandler:]` with a
//  `_WKTextExtractionInteraction` whose action is hover (7) and whose location is the pointer
//  runs WebKit's own mouse move there (`EventHandler::handleMouseMoveEvent`), so the page gets
//  trusted `pointerover`, `mouseover`, `mouseenter`, `mousemove` and the matching out and leave
//  events, and `:hover` follows, frames from other origins included. A move to a point outside
//  the web view hovers nothing, which is how the pointer leaves the page. Measured in the tvOS
//  27.2 simulator (docs/research/2026-11-09-pointer-hover.md).
//

import CoreGraphics

public enum PointerHover {
    /// `_WKTextExtractionActionHover` (_WKTextExtraction.h in WebKit's open source; iOS, macOS
    /// and visionOS 27.0). The cases before it end with scroll, 6.
    public static let hoverAction = 7

    /// `_WKTextExtractionActionClick`, the action Trusted Clicks use.
    public static let clickAction = 0

    /// Where a move goes to leave the page: above and left of the web view, where WebKit's hit
    /// test finds nothing, so every element loses `:hover` and gets its out and leave events.
    public static let outside = CGPoint(x: -10, y: -10)
}

/// One report to WebKit: the pointer is at a point (web view coordinates), or it left the page.
public enum HoverReport: Equatable, Sendable {
    case move(CGPoint)
    case leave
}

/// When the browser tells WebKit where the pointer is. A desktop mouse reports every move; here
/// each report is an asynchronous call into the web process, so the moves are coalesced: one
/// report at a time, at most one every `interval` seconds, always of the newest position, and
/// none while the pointer has not moved since the last one. A report is never made per touch or
/// synchronously: another tvOS browser that checked hover synchronously on every touch crashed on
/// tvOS 27.
public struct HoverPacer: Sendable {
    /// 20 reports a second at most: enough for a menu to open as the pointer arrives and for a
    /// player's `mousemove` to keep its controls up, without a call per display frame.
    public static let interval: Double = 0.05

    /// What WebKit was last told; nil when nothing yet, after a leave, or after the page changed.
    private var reported: CGPoint?
    private var lastReport: Double = -.infinity
    private var inFlight = false

    public init() {}

    /// The report to make now, or nil. `pointer` is where the pointer is, in the web view's
    /// coordinates, or nil while the page should not be hovered (the pointer is hidden, Scroll
    /// mode, the setting is off): the first nil after a move is a `leave`. A report returned is in
    /// flight until `finished()`.
    public mutating func next(pointer: CGPoint?, at time: Double) -> HoverReport? {
        guard !inFlight, time - lastReport >= Self.interval else { return nil }
        let report: HoverReport
        if let pointer {
            guard pointer != reported else { return nil }
            reported = pointer
            report = .move(pointer)
        } else {
            guard reported != nil else { return nil }
            reported = nil
            report = .leave
        }
        lastReport = time
        inFlight = true
        return report
    }

    /// The report WebKit was handed has finished, so the next one may go.
    public mutating func finished() { inFlight = false }

    /// The page under the pointer changed (another tab, a new page): report the pointer again even
    /// if it has not moved, so the new page learns where it is.
    public mutating func forget() { reported = nil }

    /// Whether WebKit was last told the pointer is at `point`: a click there needs no move first.
    public func hasReported(_ point: CGPoint) -> Bool { reported == point }

    /// A move to `point` was sent outside the pacer (the one before a click).
    public mutating func noteReported(_ point: CGPoint) { reported = point }
}
