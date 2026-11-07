//
//  Deadline.swift
//  BrowserCore
//
//  Waiting for work with a time limit, without stopping the work. Cancelling a task does not
//  interrupt a `withCheckedContinuation` it is suspended in (a WebKit callback, say), so a
//  timeout built on cancellation waits as long as the callback takes. This races the task
//  against a timer instead and leaves the task running.
//

import Foundation
import Synchronization

public enum Deadline {
    /// Waits until `task` finishes or `limit` passes, whichever comes first. Returns true when
    /// the task finished in time. The task is never cancelled: after a timeout it runs on.
    public static func wait(for task: Task<Void, Never>, atMost limit: Duration) async -> Bool {
        await withCheckedContinuation { continuation in
            let gate = Gate(continuation)
            let timer = Task {
                try? await Task.sleep(for: limit)
                gate.finish(false)
            }
            Task {
                await task.value
                gate.finish(true)
                timer.cancel()
            }
        }
    }

    /// Resumes the continuation once, for whichever side gets there first.
    private final class Gate: Sendable {
        private let continuation: Mutex<CheckedContinuation<Bool, Never>?>

        init(_ continuation: CheckedContinuation<Bool, Never>) {
            self.continuation = Mutex(continuation)
        }

        func finish(_ value: Bool) {
            continuation.withLock { $0.take() }?.resume(returning: value)
        }
    }
}
