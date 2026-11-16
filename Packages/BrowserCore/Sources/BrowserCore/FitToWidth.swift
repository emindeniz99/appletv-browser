//
//  FitToWidth.swift
//  BrowserCore
//
//  A zoom that makes a page's content as wide as the screen. Many sites (hurriyet.com.tr among
//  them) lay out a fixed column about 1,000 CSS pixels wide and centre it, so on a TV most of the
//  screen is empty margin. The page reports, at zoom 1, its viewport and the boxes of its outer
//  elements (`PageScripts.layoutBoxes`); the content is the widest centred box, or the whole
//  document when it is wider than the screen.
//

import Foundation

public enum FitToWidth {
    /// One element's box at zoom 1, in CSS pixels: its left edge in the document, its width and
    /// its height, and its gutter: the horizontal margins, borders and padding of its full-width
    /// ancestors (the body's margin, say). Those grow with the zoom too, so the column needs
    /// its width plus the gutter to fit; on the test page, leaving out the body's 60-pixel
    /// margins pushed the fitted column past the screen's right edge.
    public struct Box: Codable, Equatable, Sendable {
        public let x: Double
        public let width: Double
        public let height: Double
        public let gutter: Double?

        public init(x: Double, width: Double, height: Double, gutter: Double? = nil) {
            self.x = x
            self.width = width
            self.height = height
            self.gutter = gutter
        }
    }

    /// What the page reports, all at zoom 1.
    public struct Layout: Codable, Equatable, Sendable {
        public let viewportWidth: Double
        public let viewportHeight: Double
        /// `document.documentElement.scrollWidth`: wider than the viewport when the page scrolls
        /// sideways.
        public let scrollWidth: Double
        public let boxes: [Box]

        public init(viewportWidth: Double, viewportHeight: Double, scrollWidth: Double, boxes: [Box]) {
            self.viewportWidth = viewportWidth
            self.viewportHeight = viewportHeight
            self.scrollWidth = scrollWidth
            self.boxes = boxes
        }
    }

    /// A box counts as the page's column when it is at least this share of the viewport wide...
    public static let minColumnShare = 0.3
    /// ...narrower than this share (a full-width bar is not a column)...
    public static let maxColumnShare = 0.95
    /// ...at least this share of the viewport tall (a column, not a banner)...
    public static let minColumnHeightShare = 0.5
    /// ...and centred to within this share of the viewport.
    public static let centreTolerance = 0.06
    /// The fitted content keeps this share of the screen as margin, so text does not touch the
    /// screen's edges.
    public static let fill = 0.98
    /// The zoom range the browser allows.
    public static let range = ZoomSteps.range
    /// The automatic fit changes only pages that would grow by at least this factor; a page that
    /// nearly fills the screen is left as it is.
    public static let automaticMinGain = 1.15

    /// The width of the page's content in CSS pixels, or nil when the page has no centred column
    /// narrower than the screen and does not scroll sideways (it already fills the width).
    public static func contentWidth(of layout: Layout) -> Double? {
        let viewport = layout.viewportWidth
        guard viewport > 0 else { return nil }
        if layout.scrollWidth > viewport * 1.02 { return layout.scrollWidth }
        let columns = layout.boxes.filter { box in
            box.width >= viewport * minColumnShare && box.width <= viewport * maxColumnShare
                && box.height >= layout.viewportHeight * minColumnHeightShare
                && abs(box.x + box.width / 2 - viewport / 2) <= viewport * centreTolerance
        }
        guard let column = columns.max(by: { $0.width < $1.width }) else { return nil }
        return column.width + max(0, column.gutter ?? 0)
    }

    /// The zoom that makes the content fill the screen's width, in steps of 5%, within `range`;
    /// nil when there is nothing to fit. `measuredAt` is the zoom the layout was measured at: 1
    /// under CSS zoom (the script measures with the root's zoom at 1), the page's zoom under
    /// reflow zoom, where the page cannot be measured unzoomed without laying it out again. Its
    /// viewport is then the screen's width over that zoom, and a fixed column keeps its width, so
    /// the fit is the same zoom either way.
    public static func zoom(for layout: Layout, measuredAt: Double = 1) -> Double? {
        guard let content = contentWidth(of: layout), content > 0, measuredAt > 0 else { return nil }
        let exact = measuredAt * layout.viewportWidth * fill / content
        let stepped = (exact * 20).rounded(.down) / 20
        return min(range.upperBound, max(range.lowerBound, stepped))
    }

    /// The zoom Settings' automatic Fit to Width gives a page that loaded at `current`: the fit,
    /// only for a narrow page (it grows by `automaticMinGain` or more), never shrinking one.
    /// `measuredAt` as for `zoom(for:measuredAt:)`.
    public static func automaticZoom(for layout: Layout, current: Double, measuredAt: Double = 1) -> Double? {
        guard let fit = zoom(for: layout, measuredAt: measuredAt), fit >= current * automaticMinGain else { return nil }
        return fit
    }

    /// The lowest zoom the fit of a wide page gives (owner, 2026-11-14): text smaller than 100% is
    /// too small to read from across the room, so a page that needs less scrolls sideways.
    public static let wideFloor = 1.0

    /// The zoom that fits a page wider than the screen at `current`: lower than `current`, never
    /// below `wideFloor`; nil for a page that fits, or at `wideFloor` or below. Wider means its
    /// content passes the screen's width at `current` by more than 2%, the margin
    /// `contentWidth(of:)` allows: the 5% steps alone would take a page that only nearly fills
    /// the screen down a step. `measuredAt` as for `zoom(for:measuredAt:)`.
    public static func wideZoom(for layout: Layout, current: Double, measuredAt: Double = 1) -> Double? {
        guard current > wideFloor + 0.005, measuredAt > 0, let content = contentWidth(of: layout),
            content > layout.viewportWidth * measuredAt / current * 1.02,
            let fit = zoom(for: layout, measuredAt: measuredAt), fit < current - 0.005
        else { return nil }
        return max(wideFloor, fit)
    }

    /// The zoom for this load of a page that loaded at `loadedAt` and is at `current` now, or nil
    /// to leave it (DESIGN.md, The page menu). A page too wide for its zoom is fitted
    /// (`wideZoom`); with Settings' Fit Narrow Pages on, a narrow one grows (`automaticZoom`).
    /// The result is for this page only and is never kept for the site (owner, 2026-11-14): one
    /// wide article would otherwise shrink every page of its site. It never touches a site with a
    /// zoom of its own (`siteHasZoom`), nor a page the owner zoomed since it loaded; the owner's
    /// zoom always wins. `ownerZoomed` says the owner chose a zoom since the load, whatever the
    /// level is now: Zoom In then Default leaves `current` at `loadedAt`, and a layout measured
    /// while the view went back from 200% mixed the two zooms and fitted a page that fits
    /// (docs/bugs/2026-11-16-fit-after-zoom-and-default.md).
    public static func afterLoad(
        _ layout: Layout, measuredAt: Double, loadedAt: Double, current: Double, siteHasZoom: Bool,
        ownerZoomed: Bool, fitNarrowPages: Bool
    ) -> Double? {
        guard !siteHasZoom, !ownerZoomed, abs(current - loadedAt) < 0.005 else { return nil }
        if let fit = wideZoom(for: layout, current: current, measuredAt: measuredAt) { return fit }
        return fitNarrowPages ? automaticZoom(for: layout, current: current, measuredAt: measuredAt) : nil
    }
}
