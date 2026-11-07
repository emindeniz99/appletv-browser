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
}
