import Foundation
import Testing

@testable import BrowserCore

/// While tvOS asks apps to use less (`systemPrefersReducedResourceUsage`), the browser drops work
/// nobody waits for, slows what can wait, and holds a block-list conversion until the request
/// ends, without losing it.
@Suite struct ReducedResourceUseTests {

    @Test("No tab snapshots while reduced; they come back after")
    func snapshots() {
        #expect(!ReducedResourceUse.takesTabSnapshots(reduced: true))
        #expect(ReducedResourceUse.takesTabSnapshots(reduced: false))
    }

    @Test("An idle extension page stops at the next minute's check, not after five minutes")
    func extensionIdle() {
        #expect(ReducedResourceUse.extensionIdleLimit(reduced: false) == 300)
        // The idle check runs once a minute (`ExtensionBackground`): a limit under that stops the
        // page at the first check after it went quiet.
        #expect(ReducedResourceUse.extensionIdleLimit(reduced: true) < 60)
        #expect(ReducedResourceUse.extensionIdleLimit(reduced: true) > 0)
    }

    @Test("The click sweep slows down but keeps running, and the page script uses the pace it is given")
    func clickSweep() {
        let normal = ReducedResourceUse.clickSweepInterval(reduced: false)
        let reduced = ReducedResourceUse.clickSweepInterval(reduced: true)
        #expect(normal == ClickCatchers.sweepInterval)
        #expect(reduced > normal)
        // Still a few seconds, so a click catcher goes before most viewers press anything.
        #expect(reduced <= 10_000)
        #expect(ClickCatchers.script(every: reduced).contains("setInterval(sweep, \(reduced))"))
        #expect(!ClickCatchers.script(every: reduced).contains("setInterval(sweep, \(normal))"))
    }

    @Test("Without the preference, the work runs at once and nothing waits")
    func deferredRunsNow() {
        var work = ReducedResourceUse.DeferredWork()
        let runs = work.wantsToRun(reduced: false)
        #expect(runs)
        #expect(!work.isWaiting)
        let runsLater = work.preferenceChanged(reduced: false)
        #expect(!runsLater)
    }

    @Test("Held work runs once when the preference ends, and not again")
    func deferredRunsOnceAfter() {
        var work = ReducedResourceUse.DeferredWork()
        let runs = work.wantsToRun(reduced: true)
        #expect(!runs)
        #expect(work.isWaiting)
        // Still reduced: nothing yet.
        let whileReduced = work.preferenceChanged(reduced: true)
        #expect(!whileReduced)
        let whenItEnds = work.preferenceChanged(reduced: false)
        #expect(whenItEnds)
        let again = work.preferenceChanged(reduced: false)
        #expect(!again)
        #expect(!work.isWaiting)
    }

    @Test("Work that ran on its own after the preference ended is not run a second time")
    func deferredRanMeanwhile() {
        var work = ReducedResourceUse.DeferredWork()
        _ = work.wantsToRun(reduced: true)
        let ranOnItsOwn = work.wantsToRun(reduced: false)
        #expect(ranOnItsOwn)
        let runsAgain = work.preferenceChanged(reduced: false)
        #expect(!runsAgain)
    }
}
