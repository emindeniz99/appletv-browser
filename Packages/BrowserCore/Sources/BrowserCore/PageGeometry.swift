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
}
