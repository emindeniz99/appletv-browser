import BrowserRemote
import Testing

/// Moves and scrolls that queue while the TV's main thread is busy are added up into one
/// (`RemoteServer.enqueue`). The pointer stops at the screen's edge and Scroll at Screen Edges
/// reads each move's direction (`EdgePush`), so a sum across a turn is not what the phone did: the
/// e2e check "moved away from the edge, the page stops" failed when the last pushes past the
/// bottom edge and the 300-point move up came as one move of +75, which kept the pointer at the
/// edge and the page scrolling (docs/bugs/2026-11-15-edge-scroll-keeps-going.md).
@Suite struct CommandMergeTests {
    @Test("Moves the same way add up into one")
    func sameWay() {
        #expect(RemoteCommand.move(dx: 0, dy: 25).merged(with: .move(dx: 0, dy: 25)) == .move(dx: 0, dy: 50))
        #expect(RemoteCommand.move(dx: -3, dy: 4).merged(with: .move(dx: -1, dy: 0)) == .move(dx: -4, dy: 4))
        #expect(RemoteCommand.scroll(dx: 0, dy: 40).merged(with: .scroll(dx: 0, dy: 60)) == .scroll(dx: 0, dy: 100))
    }

    @Test("A move or scroll that turns back on an axis stays apart from the one before it")
    func turnStaysApart() {
        // The e2e failure: a push down past the bottom edge, then the move away up.
        #expect(RemoteCommand.move(dx: 0, dy: 375).merged(with: .move(dx: 0, dy: -300)) == nil)
        #expect(RemoteCommand.move(dx: 10, dy: 5).merged(with: .move(dx: -2, dy: 5)) == nil)
        // At the page's end a scroll down is lost, so down-then-up is not nothing.
        #expect(RemoteCommand.scroll(dx: 0, dy: 500).merged(with: .scroll(dx: 0, dy: -500)) == nil)
    }

    @Test("Other commands never merge, so a click stays where the moves before it put the pointer")
    func othersStay() {
        #expect(RemoteCommand.move(dx: 1, dy: 1).merged(with: .click) == nil)
        #expect(RemoteCommand.click.merged(with: .click) == nil)
        #expect(RemoteCommand.move(dx: 1, dy: 1).merged(with: .scroll(dx: 1, dy: 1)) == nil)
    }
}
