import BrowserCore
import Testing

/// After Home in the menu the start page showed with nothing highlighted and no press moved. Focus had
/// stayed on the browsing surface underneath it, so a guard that only looked for "nothing focused" never
/// acted. These tests pin down when the guard hands focus back.
@Suite struct FocusGuardTests {
    @Test("Focus on a covered view is recovered once the grace has passed, like no focus at all")
    func coveredCountsAsLost() {
        for holder in [FocusGuard.Holder.covered, .none] {
            var watch = FocusGuard()
            #expect(watch.check(holder: holder, isSettled: true, now: 10) == .nothing)
            #expect(watch.check(holder: holder, isSettled: true, now: 10 + FocusGuard.grace) == .recover(log: true))
        }
    }

    @Test("A loss shorter than the grace, such as the start page's fade-in, is left alone")
    func fadeInIsNotALoss() {
        var watch = FocusGuard()
        #expect(watch.check(holder: .covered, isSettled: true, now: 10) == .nothing)
        #expect(watch.check(holder: .onTop, isSettled: true, now: 10.3) == .nothing)
        #expect(watch.check(holder: .covered, isSettled: true, now: 10.5) == .nothing)
    }

    @Test("A lasting loss keeps being recovered but is logged once")
    func logsOnce() {
        var watch = FocusGuard()
        _ = watch.check(holder: .none, isSettled: true, now: 0)
        #expect(watch.check(holder: .none, isSettled: true, now: 0.5) == .recover(log: true))
        #expect(watch.check(holder: .none, isSettled: true, now: 1.0) == .recover(log: false))
        #expect(watch.check(holder: .none, isSettled: true, now: 1.5) == .recover(log: false))
    }

    @Test("A new loss after focus came back is logged again")
    func newLossLogsAgain() {
        var watch = FocusGuard()
        _ = watch.check(holder: .covered, isSettled: true, now: 0)
        _ = watch.check(holder: .covered, isSettled: true, now: 0.5)
        _ = watch.check(holder: .onTop, isSettled: true, now: 1)
        _ = watch.check(holder: .covered, isSettled: true, now: 2)
        #expect(watch.check(holder: .covered, isSettled: true, now: 2.5) == .recover(log: true))
    }

    @Test("Nothing is asked while the app is away or a screen is moving, and the loss is timed afresh after")
    func unsettledWaits() {
        var watch = FocusGuard()
        _ = watch.check(holder: .covered, isSettled: true, now: 0)
        #expect(watch.check(holder: .covered, isSettled: false, now: 5) == .nothing)
        #expect(watch.check(holder: .covered, isSettled: true, now: 5.1) == .nothing)
        #expect(watch.check(holder: .covered, isSettled: true, now: 5.5) == .recover(log: true))
    }
}
