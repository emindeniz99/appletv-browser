//
//  PageFind.swift
//  BrowserCore
//
//  Find on Page without writing into the page (docs/bugs/2026-11-16-find-on-page-shows-query.md):
//  the browser's scripts keep the matches as ranges in WebKit's client world, WebKit shows every
//  match with its find overlay (`_countStringMatches:options:maxCount:`), and the browser draws a
//  ring over the current one. Nothing goes into the page's DOM, selection or custom highlights,
//  where the page's scripts would read what the user looks for.
//

import CoreGraphics
import Foundation

public enum PageFind {
    /// At most this many matches are kept and drawn.
    public static let maxMatches = 500

    /// The `_WKFindOptions` WebKit shows every match with: case-insensitive (1 << 0) and show
    /// overlay (1 << 5), a layer over the page that dims it and leaves each match clear, in the
    /// page's own colours, with a white edge. Not show highlight (1 << 7): its yellow keeps the
    /// text's colour, so light text on a dark page, or under Dark Pages' colour filter, came out
    /// light on yellow at 1.3:1; inside the overlay's matches it read 16.3:1 under Dark Pages and
    /// 18.9:1 on a light page (measured in the tvOS 27.2 simulator, 2026-11-21). Never with
    /// `_findString:options:maxCount:` or the public `findString:withConfiguration:`: both select
    /// the match, and the page reads a selection with `getSelection()`.
    public static let overlayOptions: UInt = 1 << 0 | 1 << 5

    /// The current match, as the client world's scripts answer for it (`PageScripts.findStep`
    /// and `findRect`).
    public struct Match: Equatable, Sendable {
        /// Which match it is, from 1.
        public var index: Int
        public var total: Int
        /// Its box in page coordinates (CSS pixels from the page's top left), nil when it is not
        /// drawn (its text was hidden or removed since the search).
        public var pageRect: CGRect?
        /// The JSON viewer drew or opened rows to show it: WebKit marks only what was drawn when it
        /// was asked, so the matches are marked again.
        public var openedRows: Bool

        public init(index: Int, total: Int, pageRect: CGRect?, openedRows: Bool = false) {
            self.index = index
            self.total = total
            self.pageRect = pageRect
            self.openedRows = openedRows
        }

        /// Parses `{i, n}`, with `o` when rows opened and `{l, t, r, b, sx, sy}` (the box in the viewport and the page's
        /// scroll) when the match is drawn. Nil for anything else: no search, or no match.
        public init?(json: String?) {
            guard let data = json?.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let index = (object["i"] as? NSNumber)?.intValue, let total = (object["n"] as? NSNumber)?.intValue,
                total > 0, (1...total).contains(index)
            else { return nil }
            self.index = index
            self.total = total
            openedRows = (object["o"] as? NSNumber)?.boolValue ?? false
            let numbers = ["l", "t", "r", "b", "sx", "sy"].compactMap { (object[$0] as? NSNumber)?.doubleValue }
            if numbers.count == 6, numbers.allSatisfy(\.isFinite), numbers[2] > numbers[0], numbers[3] > numbers[1] {
                pageRect = CGRect(
                    x: numbers[0] + numbers[4], y: numbers[1] + numbers[5], width: numbers[2] - numbers[0],
                    height: numbers[3] - numbers[1])
            } else {
                pageRect = nil
            }
        }

        /// "current/total", as the find bar takes it.
        public var position: String { "\(index)/\(total)" }
    }

    /// Where a step puts the current match: smart focus's middle band (`LinkNavigation.safeArea`),
    /// cut off a little above the find bar's top edge while the bar is at the bottom. The bar is
    /// taller than the band's lower margin, so a match brought just inside the band from below
    /// was half behind it.
    public static func area(in safe: CGRect, barTop: CGFloat?) -> CGRect {
        guard let barTop, barTop - 24 < safe.maxY, barTop - 24 > safe.minY else { return safe }
        return CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: barTop - 24 - safe.minY)
    }

    /// Whether the find bar goes to the top of the screen: when the current match, after the page
    /// scrolled as far as it could toward `safe` (`area(in:barTop:)`), still lies below it,
    /// where the bar would cover it. That is a match at the very end of the page, which no scroll
    /// lifts higher. The bar comes back down for a match that is not.
    public static func barAtTop(match: CGRect?, safe: CGRect) -> Bool {
        guard let match, !match.isNull, !match.isEmpty else { return false }
        return match.maxY > safe.maxY
    }
}
