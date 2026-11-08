import BrowserCore
import Foundation
import Synchronization
import Testing

/// The launch waits for the cookie restore at most 3 s. The old timeout cancelled the restore, which cannot
/// interrupt a WebKit callback it waits in, so a stuck WebKit held the first page for as long as it liked.
///
/// No tight wall-clock bounds: under a loaded machine (several builds at once, 2026-11-08) a 1 s bound failed
/// although the code was right. Each test makes the wrong behaviour take orders of magnitude longer than the
/// right one, or impossible, so the bound can be loose.
@Suite struct DeadlineTests {
    /// A task suspended in a continuation that only the test resumes, as a WebKit callback that never
    /// answers would be.
    private final class Gate: Sendable {
        private let continuation = Mutex<CheckedContinuation<Void, Never>?>(nil)
        private let isOpen = Mutex(false)
        let finished = Mutex(false)

        func task() -> Task<Void, Never> {
            Task {
                await withCheckedContinuation { continuation in
                    let resumeNow = isOpen.withLock { open in
                        if !open { self.continuation.withLock { $0 = continuation } }
                        return open
                    }
                    if resumeNow { continuation.resume() }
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
        let start = ContinuousClock.now
        let finished = await Deadline.wait(for: task, atMost: .milliseconds(200))
        let waited = ContinuousClock.now - start
        #expect(!finished)
        // The task cannot finish until the test opens the gate, so returning at all proves the limit ended
        // the wait; the bound only guards against an absurdly late return.
        #expect(gate.finished.withLock { $0 } == false)
        #expect(waited < .seconds(30))
        // It was not cancelled: it still finishes once its callback comes.
        gate.open()
        await task.value
        #expect(gate.finished.withLock { $0 })
    }

    @Test("A task that finishes in time ends the wait at once, not at the limit")
    func finishesInTime() async {
        let task = Task<Void, Never> {}
        let start = ContinuousClock.now
        // A limit of 300 s: waiting for the limit would take 300 s, ending at once takes milliseconds.
        #expect(await Deadline.wait(for: task, atMost: .seconds(300)))
        #expect(ContinuousClock.now - start < .seconds(30))
    }
}
