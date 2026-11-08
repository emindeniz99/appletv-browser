import BrowserCore
import Foundation
import Testing

/// A web content process that ended reloaded its page every time, so a page that crashes while it loads
/// reloaded forever, in every tab, burning the memory whose lack killed it.
@Suite struct CrashRecoveryTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("The visible tab's first crash reloads the page")
    func firstCrashReloads() {
        #expect(CrashRecovery.action(isVisible: true, lastAutoReload: nil, now: now) == .reload)
    }

    @Test("A second crash soon after the automatic reload leaves the page stopped")
    func secondCrashStops() {
        let last = now.addingTimeInterval(-5)
        #expect(CrashRecovery.action(isVisible: true, lastAutoReload: last, now: now) == .showStopped)
    }

    @Test("A crash long after the last automatic reload reloads again")
    func laterCrashReloads() {
        let last = now.addingTimeInterval(-(CrashRecovery.autoReloadWindow + 1))
        #expect(CrashRecovery.action(isVisible: true, lastAutoReload: last, now: now) == .reload)
    }

    @Test("A background tab never reloads by itself; it lets go of its web view")
    func backgroundSuspends() {
        #expect(CrashRecovery.action(isVisible: false, lastAutoReload: nil, now: now) == .suspend)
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
