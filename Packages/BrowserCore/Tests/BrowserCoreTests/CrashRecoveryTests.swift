import BrowserCore
import Foundation
import Testing

/// A web content process that ended reloaded its page every time, so a page that crashes while it loads
/// reloaded forever, in every tab, burning the memory whose lack killed it. Then one reload per 30 s was
/// too few for a page that ends once more during its reload, and a page that ended a little over a minute
/// after each reload (the currency page of docs/bugs/2026-11-07-page-process-keeps-ending.md) would still
/// reload for good under a burst rule alone.
@Suite struct CrashRecoveryTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let page = URL(string: "https://example.com/rates")!

    /// The actions for endings of `page` at these seconds after `start`, in a visible tab.
    private func actions(at seconds: [TimeInterval]) -> [CrashRecovery.Action] {
        var budget = CrashRecovery.Budget()
        return seconds.map { budget.ending(isVisible: true, page: page, at: start.addingTimeInterval($0)) }
    }

    @Test("Two endings close together both reload; the third of the burst leaves the page stopped")
    func twoReloadsPerBurst() {
        #expect(actions(at: [0, 5, 10]) == [.reload, .reload, .showStopped])
    }

    @Test("A stopped page stays stopped while it keeps ending: a reload by hand gets no new budget")
    func stoppedStaysStopped() {
        #expect(actions(at: [0, 5, 10, 40, 90]) == [.reload, .reload, .showStopped, .showStopped, .showStopped])
    }

    @Test("A minute with no ending re-arms the burst")
    func quietRearms() {
        let quiet = CrashRecovery.quietToRearm
        #expect(actions(at: [0, 5, 5 + quiet, 10 + quiet]) == [.reload, .reload, .reload, .reload])
        // Just short of a minute is still the same burst.
        #expect(actions(at: [0, 5, 4 + quiet]) == [.reload, .reload, .showStopped])
    }

    @Test("A page that ends every minute stops at its sixth ending instead of reloading for good")
    func everyMinuteStops() {
        let every = CrashRecovery.quietToRearm + 5
        let result = actions(at: (0..<8).map { Double($0) * every })
        #expect(result == Array(repeating: .reload, count: 5) + [.showStopped, .showStopped, .showStopped])
    }

    @Test("A page that lasts two minutes each time keeps coming back")
    func everyTwoMinutesReloads() {
        let result = actions(at: (0..<12).map { Double($0) * 120 })
        #expect(result == Array(repeating: .reload, count: 12))
    }

    @Test("Ten quiet minutes give the long budget back")
    func longWindowRearms() {
        let every = CrashRecovery.quietToRearm + 5
        var seconds = (0..<6).map { Double($0) * every }
        seconds.append(seconds[0] + CrashRecovery.longWindow + 1)
        #expect(actions(at: seconds) == Array(repeating: .reload, count: 5) + [.showStopped, .reload])
    }

    @Test("An ending on another page starts from nothing; the fragment does not make another page")
    func perPage() {
        var budget = CrashRecovery.Budget()
        let other = URL(string: "https://example.org/")!
        let section = URL(string: "https://example.com/rates#today")!
        #expect(budget.ending(isVisible: true, page: page, at: start) == .reload)
        #expect(budget.ending(isVisible: true, page: section, at: start.addingTimeInterval(1)) == .reload)
        #expect(budget.ending(isVisible: true, page: page, at: start.addingTimeInterval(2)) == .showStopped)
        #expect(budget.ending(isVisible: true, page: other, at: start.addingTimeInterval(3)) == .reload)
    }

    @Test("A background tab never reloads by itself, and its endings use none of the budget")
    func backgroundSuspends() {
        var budget = CrashRecovery.Budget()
        for second in 0..<5 {
            let action = budget.ending(isVisible: false, page: page, at: start.addingTimeInterval(Double(second)))
            #expect(action == .suspend)
        }
        #expect(budget.ending(isVisible: true, page: page, at: start.addingTimeInterval(6)) == .reload)
        #expect(budget.ending(isVisible: true, page: page, at: start.addingTimeInterval(7)) == .reload)
    }

    @Test("The log says whether WebKit killed the page for memory or it crashed")
    func reasons() {
        // A currency page's process ended every minute or two on the TV and the log could not say
        // why. The numbers are WebKit's `_WKProcessTerminationReason`; a kill -9 in the simulator
        // arrived as 3, a crash.
        #expect(CrashRecovery.Reason.describe(0) == "memory limit")
        #expect(CrashRecovery.Reason.describe(1) == "CPU limit")
        #expect(CrashRecovery.Reason.describe(3) == "crash")
        #expect(CrashRecovery.Reason.describe(9) == "reason 9")
    }
}
