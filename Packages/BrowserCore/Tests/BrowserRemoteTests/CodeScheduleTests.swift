import Testing

@testable import BrowserRemote

/// The code on screen changes every minute, so a photo of an idle screen stops working (owner,
/// 2026-11-08), and an unused code is replaced two minutes after the screen closes. The clock is
/// the times passed in.
@Suite struct CodeScheduleTests {
    @Test("The owner's timings: a new code every minute on screen, 15 s of grace, two minutes after closing")
    func timings() {
        #expect(CodeSchedule.rotation == 60)
        #expect(CodeSchedule.rotationGrace == 15)
        #expect(CodeSchedule.closedGrace == 120)
        #expect(CodeSchedule.rotationGrace < CodeSchedule.rotation, "at most two codes pair at once")
    }

    @Test("A code never shown never rotates")
    func notShown() {
        let schedule = CodeSchedule()
        #expect(schedule.due(at: 0) == nil && schedule.due(at: 100_000) == nil)
    }

    @Test("On screen, the code rotates a minute after it first appeared, then every minute")
    func rotatesOnScreen() {
        var schedule = CodeSchedule()
        schedule.show(at: 100)
        #expect(schedule.due(at: 159.9) == nil)
        #expect(schedule.due(at: 160) == .rotate)
        schedule.newCode(at: 160.2)
        #expect(schedule.due(at: 220.1) == nil)
        #expect(schedule.due(at: 220.2) == .rotate)
    }

    @Test("A code an enrolment (or Remove) replaced gets a full minute on screen")
    func newCodeStartsOver() {
        var schedule = CodeSchedule()
        schedule.show(at: 0)
        schedule.newCode(at: 50)
        #expect(schedule.due(at: 60) == nil)
        #expect(schedule.due(at: 110) == .rotate)
    }

    @Test("Closing and reopening the screen keeps the code's minute; time off screen still counts")
    func reopenKeepsDeadline() {
        var schedule = CodeSchedule()
        schedule.show(at: 0)
        schedule.hide(at: 20)
        #expect(schedule.due(at: 59) == nil)
        schedule.show(at: 30)
        #expect(schedule.due(at: 59) == nil && schedule.due(at: 60) == .rotate)
        // Shown again after its minute ran out while closed: it rotates at once.
        schedule.hide(at: 40)
        schedule.show(at: 90)
        #expect(schedule.due(at: 90) == .rotate)
    }

    @Test("Two minutes after the screen closes, the code expires once; it does not rotate while closed")
    func expiresOffScreen() {
        var schedule = CodeSchedule()
        schedule.show(at: 0)
        schedule.hide(at: 10)
        #expect(schedule.due(at: 70) == nil, "no rotation off screen")
        #expect(schedule.due(at: 129.9) == nil)
        #expect(schedule.due(at: 130) == .expire)
        schedule.newCode(at: 130)
        #expect(schedule.due(at: 10_000) == nil, "the new code was never shown")
        schedule.show(at: 10_000)
        #expect(schedule.due(at: 10_060) == .rotate)
    }

    @Test("A test launch's time scale shortens the minute, both graces and nothing else; 1 keeps them")
    func scaled() {
        var schedule = CodeSchedule(scale: 0.25)
        schedule.show(at: 100)
        #expect(schedule.due(at: 114.9) == nil)
        #expect(schedule.due(at: 115) == .rotate, "60 s at 0.25 is 15 s")
        #expect(schedule.grace == 3.75, "15 s of grace at 0.25")
        schedule.newCode(at: 115)
        schedule.hide(at: 116)
        #expect(schedule.due(at: 145.9) == nil)
        #expect(schedule.due(at: 146) == .expire, "two minutes at 0.25 is 30 s")
        #expect(CodeSchedule().scale == 1 && CodeSchedule().grace == CodeSchedule.rotationGrace)
    }

    // A first-time user reads the typed code, finds the TV's address, opens it on the phone and
    // types it: about 70 s in the new-user walkthrough (2026-12-17), up to 150 s for a slow typist.
    // Tied to the QR code's minute, the code changed under them (C59).
    @Test("The typed code: three minutes on screen, two of grace, the same two minutes after closing")
    func typedTimings() {
        #expect(CodeSchedule.typedRotation == 180 && CodeSchedule.typedRotationGrace == 120)
        #expect(CodeSchedule.typedRotationGrace < CodeSchedule.typedRotation, "at most two typed codes pair at once")
        let typed = CodeSchedule(.typed)
        #expect(typed.rotation == 180 && typed.grace == 120)
        #expect(CodeSchedule().rotation == 60 && CodeSchedule().grace == 15, "the QR code's minute is unchanged")
    }

    @Test("Read at any second, a typed code still pairs for at least two minutes; a QR code may not")
    func typedCodeOutlastsANewUser() {
        // The code read at second `readAt` of its rotation pairs until the end of the next grace.
        func pairsFor(_ kind: CodeSchedule.Kind, readAt: Double) -> Double {
            var schedule = CodeSchedule(kind)
            schedule.show(at: 0)
            var now = 0.0
            while schedule.due(at: now) != .rotate { now += 0.5 }
            return now + schedule.grace - readAt
        }
        // Read in the code's last second on screen, it pairs for its grace and that second.
        let typed = stride(from: 0.0, to: CodeSchedule.typedRotation, by: 1).map { pairsFor(.typed, readAt: $0) }
        #expect(typed.allSatisfy { $0 > 120 }, "the worst moment to read it still leaves two minutes")
        #expect(typed.min() == CodeSchedule.typedRotationGrace + 1)
        // The QR code is for a camera, which reads it at once: read late, it is gone in 16 s.
        let scanned = stride(from: 0.0, to: CodeSchedule.rotation, by: 1).map { pairsFor(.scanned, readAt: $0) }
        #expect(scanned.min() == CodeSchedule.rotationGrace + 1)
    }

    @Test("The typed schedule rotates every three minutes on screen and expires two minutes after closing")
    func typedSchedule() {
        var schedule = CodeSchedule(.typed)
        schedule.show(at: 0)
        #expect(schedule.due(at: 60) == nil, "the QR code's minute does not reach it")
        #expect(schedule.due(at: 179.9) == nil && schedule.due(at: 180) == .rotate)
        schedule.newCode(at: 180)
        schedule.hide(at: 200)
        #expect(schedule.due(at: 319.9) == nil && schedule.due(at: 320) == .expire)
        // A test launch scales it like the QR code's.
        let scaled = CodeSchedule(.typed, scale: 0.25)
        #expect(scaled.rotation == 45 && scaled.grace == 30)
    }
}
