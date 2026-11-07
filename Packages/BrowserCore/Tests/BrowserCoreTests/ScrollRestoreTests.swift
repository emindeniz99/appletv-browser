import CoreGraphics
import Foundation
import Testing

@testable import BrowserCore

/// A background tab loses its engine to save memory, and a reload starts the page from the top.
/// Either way the user came back to the top of a long page they had read halfway down. The page
/// must come back where it was, never past its own end, and never on top of where WebKit or a
/// link's fragment already put it.
@Suite struct ScrollRestoreTests {
    let page = URL(string: "https://example.com/news?id=4")!
    let range = (min: CGPoint(x: 0, y: 0), max: CGPoint(x: 0, y: 5_000))

    @Test("A woken page goes back to where it was left")
    func restores() {
        let restore = ScrollRestore(url: page, offset: CGPoint(x: 0, y: 2_400))
        #expect(restore.target(current: .zero, range: range) == CGPoint(x: 0, y: 2_400))
    }

    @Test("A page that came back shorter stops at its end, and says it fell short")
    func clamps() {
        let restore = ScrollRestore(url: page, offset: CGPoint(x: 0, y: 9_000))
        let target = restore.target(current: .zero, range: range)
        #expect(target == CGPoint(x: 0, y: 5_000))
        #expect(restore.isShort(of: CGPoint(x: 0, y: 5_000)))
        #expect(!restore.isShort(of: CGPoint(x: 0, y: 9_000)))
    }

    @Test("A page already scrolled by WebKit or a fragment is left alone")
    func respectsScrolledPage() {
        let restore = ScrollRestore(url: page, offset: CGPoint(x: 0, y: 2_400))
        #expect(restore.target(current: CGPoint(x: 0, y: 800), range: range) == nil)
    }

    @Test("A page left at the top needs nothing")
    func topNeedsNothing() {
        let restore = ScrollRestore(url: page, offset: .zero)
        #expect(restore.target(current: .zero, range: range) == nil)
    }

    @Test("Safe Area's inset is the top, not zero")
    func insetTop() {
        let inset = (min: CGPoint(x: -90, y: -60), max: CGPoint(x: -90, y: 5_000))
        let restore = ScrollRestore(url: page, offset: CGPoint(x: -90, y: -60))
        #expect(restore.target(current: CGPoint(x: -90, y: -60), range: inset) == nil)
        let down = ScrollRestore(url: page, offset: CGPoint(x: -90, y: 1_000))
        #expect(down.target(current: CGPoint(x: -90, y: -60), range: inset) == CGPoint(x: -90, y: 1_000))
    }

    @Test("Only the same page gets the position; its fragment does not matter")
    func samePageOnly() {
        let restore = ScrollRestore(url: page, offset: CGPoint(x: 0, y: 2_400))
        #expect(restore.belongs(to: URL(string: "https://example.com/news?id=4#comments")!))
        #expect(!restore.belongs(to: URL(string: "https://example.com/news?id=5")!))
        #expect(!restore.belongs(to: nil))
    }
}
