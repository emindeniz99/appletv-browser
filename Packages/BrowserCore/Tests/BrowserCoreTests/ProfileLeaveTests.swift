import BrowserCore
import Testing

/// The order in which a browser leaves its profile (docs/design/profiles.md, Switching). The owner
/// heard the old profile's sound after a switch: the leave closed the picker and then waited for
/// the session storage and the cookie copy, the next frame lifted the picker's suspension, and the
/// old page played on (docs/bugs/2026-12-01-profile-switch-old-audio.md).
@Suite(.timeLimit(.minutes(10))) struct ProfileLeaveTests {

    @Test("Silence comes first, before anything that waits")
    func silenceFirst() {
        // Any wait lets the run loop turn: a screen that closed lifts its suspension, a page's own
        // script or a remote command plays again. Nothing may come before the silence.
        #expect(ProfileLeave.steps.first == .silence)
        #expect(ProfileLeave.steps.prefix { !$0.waits }.contains(.silence))
    }

    @Test("The tabs close after the saves: the saves read the live pages first")
    func tabsCloseAfterTheSaves() throws {
        // Session storage and the cookie copy are read from WebKit through the old pages and their
        // store; closed first, they would save nothing.
        let close = try #require(ProfileLeave.steps.firstIndex(of: .closeTabs))
        for step in [ProfileLeave.Step.readSessionStorage, .save, .backUpCookies] {
            let index = try #require(ProfileLeave.steps.firstIndex(of: step), "\(step)")
            #expect(index < close, "\(step)")
        }
    }

    @Test("WebKit's processes end last, once no page of the profile is left, and the leave does not wait")
    func processesEndLast() {
        // The GPU process, whose shader cache every profile shares, ends only once no web content
        // process needs it; a page still open would keep it, and its cache, for the next profile
        // (docs/bugs/2026-12-01-profile-switch-old-audio.md). The next profile's first web view
        // waits for it instead of the leave, so the switch shows the next profile at once.
        #expect(ProfileLeave.steps.last == .endProcesses)
        #expect(ProfileLeave.steps.dropLast().last == .closeTabs)
        #expect(!ProfileLeave.Step.endProcesses.waits)
    }

    @Test("Each step runs once")
    func eachStepOnce() {
        #expect(Set(ProfileLeave.steps).count == ProfileLeave.steps.count)
        #expect(Set(ProfileLeave.steps) == Set(ProfileLeave.Step.allCases))
    }

    @Test("The steps that wait are the ones that cross to WebKit, UIKit or the Keychain")
    func whatWaits() {
        // A step marked as not waiting that does wait would let a later edit put it before the
        // silence and pass the first test.
        #expect(!ProfileLeave.Step.silence.waits)
        #expect(ProfileLeave.Step.dismissScreens.waits)
        #expect(ProfileLeave.Step.readSessionStorage.waits)
        #expect(ProfileLeave.Step.backUpCookies.waits)
    }

    @Test("A leave whose WebKit, UIKit and Keychain waits never answer still ends, its saves and closes run")
    @MainActor func neverAnswered() async {
        // On main at 037feb4a the leave awaited each step for as long as it took: a dismissal, a
        // session storage read or a cookie read that never answered held the switch, and
        // `ProfileSwitch.isSwitching` stayed set, so no later switch could start. Returning at
        // all is the proof here; the suite's time limit catches the hang.
        let world = Unanswered()
        await ProfileLeave.run(
            limit: { $0.waits ? .milliseconds(50) : nil }, perform: { await world.perform($0) },
            timedOut: { world.timedOut.append($0) })
        #expect(world.started == ProfileLeave.steps)
        #expect(world.timedOut == ProfileLeave.steps.filter(\.waits))
        // The steps that wait for nothing ran before the leave returned, not later in the
        // background: run after the next profile is active, the save and the close would act on
        // the wrong profile's storage.
        #expect(world.finished == ProfileLeave.steps.filter { !$0.waits })
        // What timed out was not cancelled (a WebKit or UIKit callback cannot be): its answer
        // still lands after the leave, which is why the caller makes a late answer harmless.
        world.answer()
        while world.finished.count < ProfileLeave.steps.count { await Task.yield() }
        #expect(Set(world.finished) == Set(ProfileLeave.steps))
    }

    @Test("A step that answers in time ends its wait at once and is not reported")
    @MainActor func answeredInTime() async {
        // A step that waits out its limit is reported, so an empty `timedOut` proves each answer
        // ended its wait. Three steps wait, 2 minutes each at most: far above a starved runner's
        // 33.8 s (2026-12-17) and 6 minutes in all, below the suite's 10, so a leave that missed
        // the answers fails here; the time limit cannot end a wait inside Deadline.
        let world = Unanswered()
        world.answer()
        await ProfileLeave.run(
            limit: { $0.waits ? .seconds(120) : nil }, perform: { await world.perform($0) },
            timedOut: { world.timedOut.append($0) })
        #expect(world.finished == ProfileLeave.steps)
        #expect(world.timedOut.isEmpty)
    }

    @Test("With its own limits, a leave gives up on a screen that never closes")
    @MainActor func ownLimits() async {
        // The app calls `run` without limits of its own, so the steps' limits are what bound a
        // real switch. A dismissal that never calls back costs `dismissScreens.limit` (2 s).
        let world = Unanswered(stuck: [.dismissScreens])
        await ProfileLeave.run(perform: { await world.perform($0) }, timedOut: { world.timedOut.append($0) })
        #expect(world.timedOut == [.dismissScreens])
        #expect(world.finished == ProfileLeave.steps.filter { $0 != .dismissScreens })
        world.answer()
    }

    @Test("A switch where nothing answers still ends within 10 s")
    func stuckSwitchIsShort() {
        // Someone stands at the TV while the old browser is on screen with the picker gone; the
        // sum of the limits is the longest that can take.
        let total = ProfileLeave.steps.compactMap(\.limit).reduce(Duration.zero, +)
        #expect(total <= .seconds(10))
    }
}

/// UIKit, WebKit and the Keychain as the leave meets them: each step that waits gets no answer
/// until the test gives one, as a dismissal or a WebKit callback that never comes.
@MainActor private final class Unanswered {
    var started: [ProfileLeave.Step] = []
    var finished: [ProfileLeave.Step] = []
    var timedOut: [ProfileLeave.Step] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var answers = false
    /// The steps that get no answer; by default every one that waits.
    private let stuck: Set<ProfileLeave.Step>

    init(stuck: Set<ProfileLeave.Step> = Set(ProfileLeave.steps.filter(\.waits))) {
        self.stuck = stuck
    }

    func perform(_ step: ProfileLeave.Step) async {
        started.append(step)
        if stuck.contains(step), !answers {
            // Answers once the test's task is cancelled, as its time limit does: a leave that
            // waits in line for the step (main at 037feb4a) then fails at the limit instead of
            // hanging the run, which waits for every task of a test before it ends.
            await withTaskCancellationHandler {
                await withCheckedContinuation { waiting.append($0) }
            } onCancel: {
                Task { @MainActor in self.answer() }
            }
        }
        finished.append(step)
    }

    /// Every wait answers from now on, the ones already waiting too.
    func answer() {
        answers = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}
