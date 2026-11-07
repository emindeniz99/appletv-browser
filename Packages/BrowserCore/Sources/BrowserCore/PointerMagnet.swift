//
//  PointerMagnet.swift
//  BrowserCore
//
//  Snap to Links: when the pointer comes to rest just beside something clickable, it eases onto
//  it, so a link is hit without a last fiddly correction.
//

import CoreGraphics

public enum PointerMagnet {
    /// How far from a clickable element, in screen points, the pointer may rest and still be
    /// pulled onto it.
    public static let radius: CGFloat = 28
    /// How far inside a large element's edge the pointer lands.
    public static let edgeInset: CGFloat = 10
    /// How long the pointer must be still before it is pulled, in seconds.
    public static let restDelay: Double = 0.18

    /// Where the pointer resting at `pointer` should go, given the screen rectangles of the
    /// clickable elements near it, or nil to stay. It stays when it is already on one, or when
    /// none is within `radius`. Otherwise it goes onto the nearest: on each axis, to the
    /// element's centre when the element is small on that axis (no more than `2 × radius`), else
    /// to the nearest point at least `edgeInset` inside its edge. So a small button is hit in
    /// its middle, while a long text link is entered where the pointer is, not dragged sideways
    /// to its centre.
    ///
    /// `heading` is the pointer's last movement. An element behind it (the pointer just left it)
    /// does not pull: otherwise a row of arrow taps, each followed by a short rest, is pulled back
    /// onto the link it is leaving after every tap.
    public static func target(
        pointer: CGPoint, candidates: [CGRect], radius: CGFloat = radius, heading: CGVector = .zero
    ) -> CGPoint? {
        var usable = candidates.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
        if usable.contains(where: { $0.contains(pointer) }) { return nil }
        usable.removeAll { rect in
            let nearest = CGPoint(
                x: min(max(pointer.x, rect.minX), rect.maxX), y: min(max(pointer.y, rect.minY), rect.maxY))
            return (nearest.x - pointer.x) * heading.dx + (nearest.y - pointer.y) * heading.dy < 0
        }
        guard
            let nearest = usable.map({ ($0, distance(from: pointer, to: $0)) }).min(by: { $0.1 < $1.1 }),
            nearest.1 <= radius
        else { return nil }
        let rect = nearest.0
        return CGPoint(
            x: axis(pointer.x, low: rect.minX, high: rect.maxX, radius: radius),
            y: axis(pointer.y, low: rect.minY, high: rect.maxY, radius: radius))
    }

    /// The distance from `point` to the nearest point of `rect` (zero inside it).
    static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }

    private static func axis(_ value: CGFloat, low: CGFloat, high: CGFloat, radius: CGFloat) -> CGFloat {
        let extent = high - low
        if extent <= 2 * radius { return (low + high) / 2 }
        let inset = min(edgeInset, extent / 2)
        return min(max(value, low + inset), high - inset)
    }
}
