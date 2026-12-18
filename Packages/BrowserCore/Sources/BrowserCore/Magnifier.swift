//
//  Magnifier.swift
//  BrowserCore
//
//  The page menu's Magnifier (C6, docs/remote-controls.md, Magnifier): a lens beside the pointer
//  shows the page around it at twice its size, for targets too small to aim at, while the page
//  itself keeps its zoom. The pointer moves at half speed while the lens shows, and Select clicks
//  the point at the lens's middle, which is the pointer's. tvOSofaBrowse has a held-gesture lens;
//  here every hold on a page was taken, so the page menu turns it on and off
//  (docs/roadmap/candidates/c06-magnifier.md).
//
//  The lens never covers the area it shows: it sits above that area, or below it, or beside it,
//  so the target stays in view next to its enlargement. All in screen points.
//

import CoreGraphics

public enum Magnifier {
    /// How much larger the lens draws the page. On an Apple TV 4K a point is two pixels, so at 2×
    /// the lens shows the page's own pixels one to one instead of blowing them up.
    public static let zoom: Double = 2
    /// The lens's size.
    public static let lensSize = CGSize(width: 480, height: 300)
    /// The share of a move the pointer makes while the lens shows: a swipe, an arrow's step and
    /// glide, the phone's touchpad.
    public static let speed: Double = 0.5
    /// The room between the lens and the area it shows.
    public static let gap: Double = 24

    /// The area the lens shows: the lens's size divided by the zoom, centred on the pointer, so the
    /// lens's middle is where Select clicks.
    public static func source(around pointer: CGPoint) -> CGRect {
        let width = lensSize.width / zoom
        let height = lensSize.height / zoom
        return CGRect(x: pointer.x - width / 2, y: pointer.y - height / 2, width: width, height: height)
    }

    /// A pointer move while the lens shows: `speed` of it.
    public static func slowed(_ delta: CGPoint) -> CGPoint {
        CGPoint(x: delta.x * speed, y: delta.y * speed)
    }

    /// Where a lens of `lensSize` goes for the pointer at `pointer`, inside `bounds` (the screen
    /// inside its safe area). Above the area it shows, where a loupe usually sits; where that runs
    /// past the top, below it; then to its right, then its left. Along the other
    /// axis it is centred on the pointer and kept inside `bounds`. Only a `bounds` too small for any
    /// of the four leaves the lens over the area (clamped above it), which no TV screen is.
    public static func lens(for pointer: CGPoint, in bounds: CGRect) -> CGRect {
        let area = source(around: pointer)
        let size = lensSize
        let x = clamp(pointer.x - size.width / 2, bounds.minX, bounds.maxX - size.width)
        let y = clamp(pointer.y - size.height / 2, bounds.minY, bounds.maxY - size.height)
        let candidates = [
            CGRect(x: x, y: area.minY - gap - size.height, width: size.width, height: size.height),
            CGRect(x: x, y: area.maxY + gap, width: size.width, height: size.height),
            CGRect(x: area.maxX + gap, y: y, width: size.width, height: size.height),
            CGRect(x: area.minX - gap - size.width, y: y, width: size.width, height: size.height),
        ]
        if let fits = candidates.first(where: { bounds.contains($0) }) { return fits }
        let above = candidates[0]
        return CGRect(
            x: x, y: clamp(above.minY, bounds.minY, bounds.maxY - size.height), width: size.width,
            height: size.height)
    }

    /// `value` kept between `low` and `high`; `low` wins when they cross.
    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        max(low, min(high, value))
    }
}
