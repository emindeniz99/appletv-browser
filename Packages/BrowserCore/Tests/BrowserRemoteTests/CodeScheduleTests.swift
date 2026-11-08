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
}
