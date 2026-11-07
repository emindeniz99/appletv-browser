import BrowserCore
import Foundation
import Testing

/// The tab session was saved two seconds after the last change. A page that changed every second never let
/// the save run, so a kill lost every page the user had opened since it started.
@Suite struct SaveScheduleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("A single change saves after the pause")
    func singleChange() {
        var schedule = SaveSchedule(delay: 2, maxWait: 10)
        #expect(schedule.changed(at: start) == start.addingTimeInterval(2))
    }

    @Test("Changes every second still save within the maximum wait of the first one")
    func steadyChangesStillSave() {
        var schedule = SaveSchedule(delay: 2, maxWait: 10)
        var due = schedule.changed(at: start)
        for second in 1...30 {
            let now = start.addingTimeInterval(TimeInterval(second))
            if now >= due {
                #expect(now <= start.addingTimeInterval(10))
                schedule.saved()
                return
            }
            due = schedule.changed(at: now)
        }
        Issue.record("the save never came due")
    }

    @Test("After a save the next change starts a new wait")
    func savedResets() {
        var schedule = SaveSchedule(delay: 2, maxWait: 10)
        _ = schedule.changed(at: start)
        schedule.saved()
        let later = start.addingTimeInterval(20)
        #expect(schedule.changed(at: later) == later.addingTimeInterval(2))
    }
}
