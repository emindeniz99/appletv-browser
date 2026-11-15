import Testing

@testable import BrowserCore

/// On the Apple TV a Play/Pause press over playing page media goes to the media, never to the
/// app, so a single press can only play or pause it. Two presses close together raise the toolbar
/// instead (design C of docs/bugs/2026-11-08-held-play-pause-missed.md), and must leave the media
/// as it was; one press must keep doing exactly what it did.
@Suite struct MediaDoublePressTests {
    @Test("One press is only a pause: the toolbar stays down")
    func singlePress() {
        var rule = MediaDoublePress()
        let r1 = rule.command(.pause, at: 10)
        #expect(!r1)
    }

    @Test("Two presses within half a second raise the toolbar")
    func doublePress() {
        var rule = MediaDoublePress()
        let r2 = rule.command(.pause, at: 10)
        #expect(!r2)
        let r3 = rule.command(.play, at: 10.2)
        #expect(r3, "XCUIRemote's two presses come about 0.2 s apart")
        let r4 = rule.command(.pause, at: 20)
        #expect(!r4)
        let r5 = rule.command(.play, at: 20 + MediaDoublePress.window)
        #expect(r5, "half a second still counts")
    }

    /// Someone pausing, then playing again a moment later, did not ask for the toolbar.
    @Test("Two presses further apart are a pause and a play")
    func slowPresses() {
        var rule = MediaDoublePress()
        let r6 = rule.command(.pause, at: 10)
        #expect(!r6)
        let r7 = rule.command(.play, at: 10.6)
        #expect(!r7)
        let r8 = rule.command(.pause, at: 10.9)
        #expect(r8, "the later press starts the next pair")
    }

    @Test("A third quick press starts over, so it does not raise the toolbar again")
    func thirdPress() {
        var rule = MediaDoublePress()
        let r9 = rule.command(.pause, at: 10)
        #expect(!r9)
        let r10 = rule.command(.play, at: 10.2)
        #expect(r10)
        let r11 = rule.command(.pause, at: 10.4)
        #expect(!r11)
    }

    /// Each press toggled the media, so a double press leaves it as it was; when the second press
    /// reached the app instead, the app must put back what the first one did.
    @Test("A press that reaches the app right after a media command undoes that command")
    func pressAfterCommand() {
        var rule = MediaDoublePress()
        let r12 = rule.command(.pause, at: 10)
        #expect(!r12)
        let r13 = rule.pressReachedApp(at: 10.3)
        #expect(r13 == .pause)
        #expect(MediaDoublePress.Command.pause.undo == .play)
        #expect(MediaDoublePress.Command.play.undo == .pause)
        let r14 = rule.command(.pause, at: 10.4)
        #expect(!r14, "the pair is used up")
    }

    @Test("A press on its own changes nothing about the media")
    func pressAlone() {
        var rule = MediaDoublePress()
        let r15 = rule.pressReachedApp(at: 10)
        #expect(r15 == nil)
        let r16 = rule.command(.pause, at: 11)
        #expect(!r16)
        let r17 = rule.pressReachedApp(at: 12)
        #expect(r17 == nil, "a press long after a command is not its second")
        let r18 = rule.command(.pause, at: 12.1)
        #expect(!r18, "and it forgets the command")
    }

    @Test("A clock that went backwards is no double press")
    func clockBackwards() {
        var rule = MediaDoublePress()
        let r19 = rule.command(.pause, at: 10)
        #expect(!r19)
        let r20 = rule.command(.play, at: 9.9)
        #expect(!r20)
    }
}
