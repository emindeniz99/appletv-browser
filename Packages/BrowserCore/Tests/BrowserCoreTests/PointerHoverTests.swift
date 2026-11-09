import BrowserCore
import CoreGraphics
import Testing

/// Hover tells WebKit where the pointer is through an asynchronous call into the web process. The
/// pacer is what keeps that from becoming a call per touch: another tvOS browser that checked
/// hover synchronously on every touch crashed on tvOS 27. It must still follow the pointer closely
/// enough for a menu to open as it arrives, and make the pointer leave the page when it goes.
@Suite struct PointerHoverTests {
    let a = CGPoint(x: 100, y: 200)
    let b = CGPoint(x: 400, y: 200)

    @Test("The first position is reported at once")
    func firstMove() {
        var pacer = HoverPacer()
        #expect(pacer.next(pointer: a, at: 10) == .move(a))
    }

    @Test("Nothing new goes while a report is in flight, however far the pointer moves")
    func oneAtATime() {
        var pacer = HoverPacer()
        _ = pacer.next(pointer: a, at: 10)
        #expect(pacer.next(pointer: b, at: 11) == nil)
        pacer.finished()
        #expect(pacer.next(pointer: b, at: 11) == .move(b))
    }

    @Test("Reports are at least the interval apart, and the newest position wins")
    func coalesced() {
        var pacer = HoverPacer()
        _ = pacer.next(pointer: a, at: 10)
        pacer.finished()
        // A touch surface moves the pointer every display frame (16 ms): those in between drop.
        #expect(pacer.next(pointer: CGPoint(x: 120, y: 200), at: 10.016) == nil)
        #expect(pacer.next(pointer: CGPoint(x: 140, y: 200), at: 10.033) == nil)
        #expect(pacer.next(pointer: b, at: 10 + HoverPacer.interval) == .move(b))
    }

    @Test("A pointer at rest is not reported again, so a player's controls can hide when idle")
    func restingPointer() {
        var pacer = HoverPacer()
        _ = pacer.next(pointer: a, at: 10)
        pacer.finished()
        for t in stride(from: 10.1, to: 13, by: 0.1) { #expect(pacer.next(pointer: a, at: t) == nil) }
    }

    @Test("When the pointer goes, the mouse leaves the page once")
    func leaveOnce() {
        var pacer = HoverPacer()
        _ = pacer.next(pointer: a, at: 10)
        pacer.finished()
        #expect(pacer.next(pointer: nil, at: 11) == .leave)
        pacer.finished()
        #expect(pacer.next(pointer: nil, at: 12) == nil)
    }

    @Test("Nothing to leave when nothing was hovered")
    func noLeaveBeforeMove() {
        var pacer = HoverPacer()
        #expect(pacer.next(pointer: nil, at: 10) == nil)
    }

    @Test("Coming back after a leave reports the pointer even where it was before")
    func backAfterLeave() {
        var pacer = HoverPacer()
        _ = pacer.next(pointer: a, at: 10)
        pacer.finished()
        _ = pacer.next(pointer: nil, at: 11)
        pacer.finished()
        #expect(pacer.next(pointer: a, at: 12) == .move(a))
    }

    @Test("A new page or tab under a resting pointer learns where it is")
    func forgetOnPageChange() {
        var pacer = HoverPacer()
        _ = pacer.next(pointer: a, at: 10)
        pacer.finished()
        pacer.forget()
        #expect(pacer.next(pointer: a, at: 11) == .move(a))
    }

    @Test("A move sent before a click counts, so it is not sent twice")
    func clickMove() {
        var pacer = HoverPacer()
        #expect(!pacer.hasReported(a))
        pacer.noteReported(a)
        #expect(pacer.hasReported(a))
        #expect(pacer.next(pointer: a, at: 10) == nil)
    }

    @Test("The hover action is WebKit's, after its click and scroll actions")
    func actions() {
        // _WKTextExtraction.h: Click 0, SelectText 1, SelectMenuItem 2, TextInput 3, KeyPress 4,
        // HighlightText 5, Scroll 6, Hover 7. A wrong number would make WebKit click or scroll.
        #expect(PointerHover.clickAction == 0)
        #expect(PointerHover.hoverAction == 7)
        // A leave must land outside any web view, where WebKit's hit test finds nothing.
        #expect(PointerHover.outside.x < 0 && PointerHover.outside.y < 0)
    }
}
