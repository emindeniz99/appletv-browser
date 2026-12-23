//
//  PageFindTests.swift
//  BrowserCoreTests
//
//  Find on Page's answers from the client world and where its bar sits (`PageFind`). The page
//  side, that the page sees nothing of a search, is `PageIsolationTests` in the simulator
//  (docs/bugs/2026-11-16-find-on-page-shows-query.md).
//

import CoreGraphics
import Foundation
import Testing

@testable import BrowserCore

struct PageFindTests {
    @Test func aMatchIsPlacedOnThePageByItsBoxAndTheScroll() throws {
        // The ring is drawn in page coordinates (`screenRect(forPage:)`): the viewport box plus the
        // scroll, or it would sit a screen away from the match on a scrolled page.
        let match = try #require(
            PageFind.Match(json: #"{"i":3,"n":3,"l":100,"t":40,"r":260,"b":72,"sx":0,"sy":3500}"#))
        #expect(match.index == 3)
        #expect(match.total == 3)
        #expect(match.pageRect == CGRect(x: 100, y: 3540, width: 160, height: 32))
        #expect(match.position == "3/3")
    }

    @Test func aMatchWithoutABoxKeepsItsPlaceButGetsNoRing() throws {
        // Its text was hidden or removed since the search: the bar still counts it, the ring goes.
        let match = try #require(PageFind.Match(json: #"{"i":2,"n":5}"#))
        #expect(match.position == "2/5")
        #expect(match.pageRect == nil)
        let flat = try #require(PageFind.Match(json: #"{"i":1,"n":1,"l":10,"t":10,"r":10,"b":30,"sx":0,"sy":0}"#))
        #expect(flat.pageRect == nil)
    }

    @Test func aMatchTheJSONViewerOpenedRowsForSaysSo() throws {
        // WebKit marked the rows drawn when the search began; the browser marks them again only
        // when a step drew more, so an ordinary step does not redraw the overlay.
        #expect(try #require(PageFind.Match(json: #"{"i":1,"n":2,"o":1}"#)).openedRows)
        #expect(try !#require(PageFind.Match(json: #"{"i":1,"n":2}"#)).openedRows)
    }

    @Test func noSearchOrNoMatchIsNoMatch() {
        // '' is what the scripts answer with no search or nothing found; the bar then says 0/0.
        for json in ["", "null", "{}", #"{"i":0,"n":0}"#, #"{"i":4,"n":3}"#, #"{"i":"1","n":"2"}"#, "not json"] {
            #expect(PageFind.Match(json: json) == nil, "\(json)")
        }
        #expect(PageFind.Match(json: nil) == nil)
    }

    @Test func webKitShowsWhatTheBarCountsInThePagesOwnColours() {
        // Case-insensitive, as the client world's search, so WebKit shows the matches the bar
        // counts. The overlay (32) leaves each match in the page's own colours; the highlight
        // (128) would put yellow under light text on a dark page or under Dark Pages (1.3:1).
        // Nothing that would make WebKit select a match: that is `_findString:`, which the browser
        // never calls, since the page reads a selection.
        #expect(PageFind.overlayOptions & 1 != 0)
        #expect(PageFind.overlayOptions & 32 != 0)
        #expect(PageFind.overlayOptions & 128 == 0)
        #expect(PageFind.overlayOptions == 33)
    }

    @Test func aMatchFromBelowStopsAboveTheBar() {
        // The bar's top edge is at 835 of 1080, above the middle band's end at 864: a match the
        // scroll brought just inside the band was half behind the bar.
        let safe = CGRect(x: 115, y: 216, width: 1690, height: 648)
        let area = PageFind.area(in: safe, barTop: 835)
        #expect(area == CGRect(x: 115, y: 216, width: 1690, height: 595))
        let below = CGRect(x: 300, y: 1500, width: 140, height: 34)
        let delta = LinkNavigation.revealDelta(rect: below, safe: area)
        #expect(below.offsetBy(dx: 0, dy: -delta.y).maxY < 835)
        // Before the bar was laid out, or one below the band, the band stays as it is.
        #expect(PageFind.area(in: safe, barTop: nil) == safe)
        #expect(PageFind.area(in: safe, barTop: 1000) == safe)
    }

    @Test func theBarGoesUpOnlyForAMatchItWouldCover() {
        let safe = CGRect(x: 115, y: 216, width: 1690, height: 648)
        // In the middle band, where a step scrolls a match to: the bar stays at the bottom.
        #expect(!PageFind.barAtTop(match: CGRect(x: 300, y: 500, width: 200, height: 40), safe: safe))
        // At the very end of the page, the scroll could not lift it out of the bottom band.
        #expect(PageFind.barAtTop(match: CGRect(x: 300, y: 960, width: 200, height: 40), safe: safe))
        // At the very top of the page: the bar must not move up over it.
        #expect(!PageFind.barAtTop(match: CGRect(x: 300, y: 60, width: 200, height: 40), safe: safe))
        #expect(!PageFind.barAtTop(match: nil, safe: safe))
    }
}
