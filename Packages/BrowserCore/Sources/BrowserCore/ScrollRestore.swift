//
//  ScrollRestore.swift
//  BrowserCore
//
//  Where a tab's page was scrolled to, kept across a reload and across the suspension that frees
//  a background tab's engine, so the page comes back where the user left it (after Nebula's
//  BrowserTabCoordinator, which restores a woken tab's offset clamped to the page).
//

import CoreGraphics
import Foundation

public struct ScrollRestore: Sendable, Equatable {
    /// The page the position belongs to.
    public let url: URL
    /// The scroll view's content offset when the page was left.
    public let offset: CGPoint

    public init(url: URL, offset: CGPoint) {
        self.url = url
        self.offset = offset
    }

    /// Whether `loaded` is the page this position was taken on. The fragment does not count: a
    /// page reloaded at `#section` is the same page.
    public func belongs(to loaded: URL?) -> Bool {
        guard let loaded else { return false }
        return Self.withoutFragment(loaded) == Self.withoutFragment(url)
    }

    /// The offset to scroll the reloaded page to, clamped to `range` (the page may have come back
    /// shorter), or nil when there is nothing to do: the position was the top, or the page is
    /// already scrolled away from the top (WebKit put it back itself, or a fragment moved it).
    public func target(current: CGPoint, range: (min: CGPoint, max: CGPoint)) -> CGPoint? {
        guard abs(current.y - range.min.y) <= 1, abs(current.x - range.min.x) <= 1 else { return nil }
        let clamped = CGPoint(
            x: max(range.min.x, min(range.max.x, offset.x)),
            y: max(range.min.y, min(range.max.y, offset.y)))
        guard abs(clamped.y - current.y) > 1 || abs(clamped.x - current.x) > 1 else { return nil }
        return clamped
    }

    /// Whether `applied` stopped short of the saved position because the page was shorter, so a
    /// later try, once more of the page has loaded, could get closer.
    public func isShort(of applied: CGPoint) -> Bool {
        offset.y - applied.y > 1 || offset.x - applied.x > 1
    }

    private static func withoutFragment(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        return components?.string ?? url.absoluteString
    }
}
