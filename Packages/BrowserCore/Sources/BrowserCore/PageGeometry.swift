//
//  PageGeometry.swift
//  BrowserCore
//
//  Converting between the TV screen and the web page.
//

import CoreGraphics

public enum PageGeometry {
    /// Maps a point in the web view's scroll view (content coordinates, in points) to CSS
    /// page coordinates. The engine draws the page into its scroll view at `zoomScale` points
    /// per CSS pixel, so a desktop page laid out 980 px wide on a 1920 pt screen has a zoom
    /// scale near 2. Subtracting `window.scrollX/Y` in the page then gives client coordinates.
    public static func pagePoint(contentPoint: CGPoint, zoomScale: CGFloat) -> CGPoint {
        let scale = zoomScale.isFinite && zoomScale > 0 ? zoomScale : 1
        return CGPoint(x: contentPoint.x / scale, y: contentPoint.y / scale)
    }

    /// The smallest and largest content offsets a scroll view can rest at: from `-inset.top`
    /// (and `-inset.left`) to where the bottom (and right) edge of the content meets the bottom
    /// of the view, never above the top for content shorter than the view.
    public static func scrollRange(
        contentSize: CGSize, boundsSize: CGSize, inset: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat)
    ) -> (min: CGPoint, max: CGPoint) {
        let low = CGPoint(x: -inset.left, y: -inset.top)
        let high = CGPoint(
            x: max(low.x, contentSize.width - boundsSize.width + inset.right),
            y: max(low.y, contentSize.height - boundsSize.height + inset.bottom))
        return (low, high)
    }

    /// The page's two ends for Top and Bottom in the menu.
    public enum Edge: Sendable { case top, bottom }

    /// The offset that shows the top or the bottom of the page, keeping the horizontal position.
    public static func offset(
        scrolledTo edge: Edge, current: CGPoint, contentSize: CGSize, boundsSize: CGSize,
        inset: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat)
    ) -> CGPoint {
        let range = scrollRange(contentSize: contentSize, boundsSize: boundsSize, inset: inset)
        return CGPoint(x: current.x, y: edge == .top ? range.min.y : range.max.y)
    }
}
