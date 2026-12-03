import BrowserCore
import Testing

/// A profile leave waits for WebKit's GPU process to end before it removes the shader cache that
/// every profile shares (docs/bugs/2026-12-01-profile-switch-old-audio.md). The wait must end
/// when the process does, and must give up: a GPU process that lives on may not hold the switch.
@Suite struct ProcessExitTests {

    @Test("The wait ends when the process does, and says how long it took")
    func endsWithTheProcess() async {
        let clock = StepClock()
        var asked = 0
        let outcome = await ProcessExit.wait(limit: .seconds(5), interval: .milliseconds(100), clock: clock) {
            asked += 1
            return asked <= 3
        }
        // Three answers of "running", three sleeps, then "gone": the cache may go now.
        #expect(outcome == .ended(after: .milliseconds(300)))
        #expect(asked == 4)
    }

    @Test("A process already gone costs the switch no wait")
    func alreadyGone() async {
        let clock = StepClock()
        let outcome = await ProcessExit.wait(limit: .seconds(5), interval: .milliseconds(100), clock: clock) { false }
        #expect(outcome == .ended(after: .zero))
        #expect(clock.sleeps == 0)
    }

    @Test("A process that lives on is given up on at the limit")
    func givesUp() async {
        let clock = StepClock()
        var asked = 0
        let outcome = await ProcessExit.wait(limit: .seconds(5), interval: .milliseconds(100), clock: clock) {
            asked += 1
            return true
        }
        // The leave goes on without removing the cache: deleting it under a live process frees
        // nothing of what the process holds in memory.
        #expect(outcome == .stillRunning)
        #expect(clock.sleeps == 50)
        #expect(asked == 51)
    }
}

/// A clock whose sleeps take no time: each moves `now` to its deadline.
private final class StepClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
    }

    private(set) var now = Instant(offset: .zero)
    private(set) var sleeps = 0
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        sleeps += 1
        now = deadline
    }
}

/// What the leave makes of the old profile's process pools (docs/bugs/2026-12-01-profile-switch-old-audio.md).
@Suite struct LeaveGPUProcessTests {

    @Test("A pool that names the GPU process is the one waited for")
    func running() {
        // Pools that never drew a page answer 0; the GPU process is one for the app.
        #expect(LeaveGPUProcess(poolAnswers: [0, 4321, 0]) == .running(pid: 4321))
    }

    @Test("Pages that ran in pools naming no GPU process are a fault, never an end")
    func unnamed() {
        // The 2026-12-04 failure: the leave asked a pool no page ran in, read 0, logged "ended 0 ms"
        // and the next profile compiled Guest's program from the cache in 4 ms.
        #expect(LeaveGPUProcess(poolAnswers: [0]) == .unnamed(pools: 1))
        #expect(LeaveGPUProcess(poolAnswers: [0, 0, 0]) == .unnamed(pools: 3))
    }

    @Test("No page since the last leave leaves nothing to wait for")
    func noPages() {
        #expect(LeaveGPUProcess(poolAnswers: []) == .noPages)
    }
}
