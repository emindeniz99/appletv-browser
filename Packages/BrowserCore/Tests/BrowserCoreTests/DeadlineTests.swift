import BrowserCore
import Foundation
import Synchronization
import Testing

/// The launch waits for the cookie restore at most 3 s. The old timeout cancelled the restore, which cannot
/// interrupt a WebKit callback it waits in, so a stuck WebKit held the first page for as long as it liked.
///
/// No wall-clock bounds. A 1 s bound failed on a loaded Mac (several builds at once, 2026-11-08), and a 30 s
/// one failed on a starved CI runner (2026-12-17: 33.8 s for a task that does nothing, while the suites
/// around it ran in parallel). The evidence is which side ended the wait: the task cannot finish, or the
/// limit cannot pass. A wait that never ends is caught by the time limit, which only a hang reaches.
@Suite(.timeLimit(.minutes(10))) struct DeadlineTests {
    /// A task suspended in a continuation that only the test resumes, as a WebKit callback that never
    /// answers would be. Cancelling the task opens the gate too: Swift Testing ends a test at its time
    /// limit by cancelling it and then waits for its tasks, so a gate that ignored cancellation would
    /// hold a broken run past the limit (docs/testing.md, Timing in tests).
    private final class Gate: Sendable {
        private let continuation = Mutex<CheckedContinuation<Void, Never>?>(nil)
        private let isOpen = Mutex(false)
        let finished = Mutex(false)

        func task() -> Task<Void, Never> {
            Task {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { continuation in
                        let resumeNow = isOpen.withLock { open in
                            if !open { self.continuation.withLock { $0 = continuation } }
                            return open
                        }
                        if resumeNow { continuation.resume() }
                    }
                } onCancel: {
                    open()
                }
                finished.withLock { $0 = true }
            }
        }

        func open() {
            isOpen.withLock { $0 = true }
            continuation.withLock { waiting in
                waiting?.resume()
                waiting = nil
            }
        }
    }

    @Test("A task that does not finish in time gives up the wait at the limit, without cancelling it")
    func timesOut() async {
        let gate = Gate()
        let task = gate.task()
        // The gated task is not the test's child, so the time limit's cancellation is passed on: a wait
        // that never ends at the limit then fails on `finished` instead of hanging the run.
        let finished = await withTaskCancellationHandler {
            await Deadline.wait(for: task, atMost: .milliseconds(200))
        } onCancel: {
            task.cancel()
        }
        #expect(!finished)
        // The task cannot finish until the test opens the gate, so returning at all proves the limit ended
        // the wait.
        #expect(gate.finished.withLock { $0 } == false)
        // It was not cancelled: it still finishes once its callback comes.
        #expect(!task.isCancelled)
        gate.open()
        await task.value
        #expect(gate.finished.withLock { $0 })
    }

    @Test("A task that finishes in time ends the wait at once, not at the limit")
    func finishesInTime() async {
        let task = Task<Void, Never> {}
        // Only the task finishing returns true; the limit returns false. The limit is far above a starved
        // runner's 33.8 s (2026-12-17) and below the suite's 10 minutes, so a Deadline that missed the
        // finish fails here instead of waiting past the time limit, which cannot end its wait.
        #expect(await Deadline.wait(for: task, atMost: .seconds(300)))
    }
}
