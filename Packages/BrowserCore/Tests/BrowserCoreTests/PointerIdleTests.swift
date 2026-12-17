import BrowserCore
import Testing

/// Hide Pointer When Idle (C3): an arrow left over an in-page video or a page being read is in the
/// way, so the pointer fades after a few still seconds. The press after it faded must not click,
/// because the viewer cannot see where it would land; a pointer that faded under a held grab, or
/// that is already gone when a screen closes, would leave the viewer aiming blind. The times are
/// the caller's clock, fed in here: nothing waits.
@Suite struct PointerIdleTests {
    @Test("The pointer fades once, after the wait, not before")
    func fadesAfterTheWait() {
        var idle = PointerIdle(now: 100)
        let fadedEarly = idle.tick(at: 104.9, canHide: true)
        #expect(!fadedEarly, "faded before the wait was over")
        #expect(!idle.isHidden)
        let faded = idle.tick(at: 105, canHide: true)
        #expect(faded, "did not fade after \(PointerIdle.delay) s")
        #expect(idle.isHidden)
        let fadedAgain = idle.tick(at: 106, canHide: true)
        #expect(!fadedAgain, "a faded pointer fades again: the animation restarts each frame")
    }

    @Test("A move shows the pointer and starts the wait again")
    func moveRestartsTheWait() {
        var idle = PointerIdle(now: 0)
        let wasHidden = idle.moved(at: 3)
        #expect(!wasHidden, "a shown pointer reported as brought back")
        let fadedEarly = idle.tick(at: 7, canHide: true)
        #expect(!fadedEarly, "the wait did not start again at the move")
        let faded = idle.tick(at: 8, canHide: true)
        #expect(faded)
        let broughtBack = idle.moved(at: 9)
        #expect(broughtBack, "a move did not say it brought the faded pointer back")
        #expect(!idle.isHidden)
    }

    @Test("The first Select after the fade only brings the pointer back; the next one clicks")
    func firstSelectOnlyReveals() {
        var idle = PointerIdle(now: 0)
        _ = idle.tick(at: 5, canHide: true)
        let onlyReveals = idle.select(at: 6)
        #expect(onlyReveals, "a Select on a faded pointer would click where nobody can see")
        #expect(!idle.isHidden)
        let revealsAgain = idle.select(at: 6.5)
        #expect(!revealsAgain, "the Select after the pointer came back did not click")
    }

    @Test("Where the pointer must stay (Drag mode, smart focus, a screen) it never fades")
    func neverFadesWhereItMustStay() {
        var idle = PointerIdle(now: 0)
        let fadedInPanel = idle.tick(at: 60, canHide: false)
        #expect(!fadedInPanel)
        #expect(!idle.isHidden)
        // Back on the page after a minute in a panel: the wait starts now, not a minute ago.
        let fadedAtOnce = idle.tick(at: 61, canHide: true)
        #expect(!fadedAtOnce, "the pointer faded the moment the screen closed")
        let faded = idle.tick(at: 65, canHide: true)
        #expect(faded)
        // A faded pointer shows again once it may not be hidden (a grab started, a screen opened).
        _ = idle.tick(at: 66, canHide: false)
        #expect(!idle.isHidden, "the pointer stayed faded in a place it must show")
    }

    @Test("A test's shorter wait is the one used")
    func shorterWait() {
        var idle = PointerIdle(now: 0, wait: 1)
        let faded = idle.tick(at: 1, canHide: true)
        #expect(faded)
    }
}
