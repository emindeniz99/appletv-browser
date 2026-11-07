import BrowserCore
import Foundation
import Synchronization
import Testing

/// The launch waits for the cookie restore at most 3 s. The old timeout cancelled the restore, which cannot
/// interrupt a WebKit callback it waits in, so a stuck WebKit held the first page for as long as it liked.
@Suite struct DeadlineTests {
    private final class Flag: Sendable {
        let value = Mutex(false)
    }

    /// A task suspended in a continuation that only a 1.5 s timer resumes, as a WebKit callback would.
    private func slowTask(done: Flag) -> Task<Void, Never> {
        Task {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { continuation.resume() }
            }
            done.value.withLock { $0 = true }
        }
    }

    @Test("A task that does not finish in time gives up the wait at the limit")
    func timesOut() async {
        let done = Flag()
        let task = slowTask(done: done)
        let start = ContinuousClock.now
        let finished = await Deadline.wait(for: task, atMost: .milliseconds(200))
        let waited = ContinuousClock.now - start
        #expect(!finished)
        #expect(waited < .seconds(1))
        // It was not cancelled: it still finishes afterwards.
        await task.value
        #expect(done.value.withLock { $0 })
    }

    @Test("A task that finishes in time ends the wait at once")
    func finishesInTime() async {
        let task = Task<Void, Never> {}
        let start = ContinuousClock.now
        #expect(await Deadline.wait(for: task, atMost: .seconds(5)))
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}
