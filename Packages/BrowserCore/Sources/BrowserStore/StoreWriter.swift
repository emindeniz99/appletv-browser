//
//  StoreWriter.swift
//  BrowserStore
//
//  The one serial queue a store's writes go through (docs/storage.md, Writing). A write carries
//  its list's generation; the queue drops one older than what it already wrote for that list, so
//  an older encode never lands over a newer edit. Cancelling (a profile being deleted) drops every
//  write not yet made, and `wait` returns once the one in flight is done, so no write can bring
//  the profile's suites back after they are removed. A job may write another suite than the
//  writer's own (history's hot suite goes through the churn writer, so a merge's writes keep their
//  order), and may name a write that must have landed before it is made.
//

import BrowserCore
import Foundation
import Synchronization

final class StoreWriter: Sendable {
    /// What a write's encoding came to.
    enum Encoded: Sendable {
        /// The blob to store, nil to remove the key.
        case blob(Data?)
        /// The list's blob would take `bytes`, past its share: nothing is written, and the store
        /// trims the list and writes again.
        case overShare(bytes: Int)
    }

    /// How a write ended, reported on the main actor.
    enum Outcome: Sendable, Equatable {
        case written(bytes: Int)
        case removed
        case overShare(bytes: Int)
        /// The suite would have passed its cap; the stored blob stays.
        case refused(bytes: Int)
        /// A newer generation of the list was already written, or the writer was cancelled.
        case skipped
        /// The write the job names in `after` has not landed; nothing was written.
        case waiting
        case failed(String)
    }

    struct Job: Sendable {
        let key: String
        let generation: Int
        /// The suite written; the writer's own when nil.
        var suite: StoreSuite?
        /// A write that must have landed first: this job writes only once the writer has written
        /// that key at that generation or a later one (a merge's cold blob after its hot one).
        var after: (key: String, generation: Int)?
        let encode: @Sendable () throws -> Encoded

        init(
            key: String, generation: Int, suite: StoreSuite? = nil, after: (key: String, generation: Int)? = nil,
            encode: @escaping @Sendable () throws -> Encoded
        ) {
            self.key = key
            self.generation = generation
            self.suite = suite
            self.after = after
            self.encode = encode
        }
    }

    let suite: StoreSuite
    private let queue = DispatchQueue(label: "local.appletvbrowser.store.writer", qos: .utility)

    private struct State {
        var written: [String: Int] = [:]
        var cancelled = false
    }

    private let state = Mutex(State())

    init(suite: StoreSuite) {
        self.suite = suite
    }

    /// Runs `job` on the queue, then `report` with how it ended.
    func submit(_ job: Job, report: @escaping @Sendable (String, Int, Outcome) -> Void) {
        queue.async { [self] in report(job.key, job.generation, run(job)) }
    }

    /// Runs `job` on the queue and waits for it.
    func runNow(_ job: Job) -> Outcome { queue.sync { run(job) } }

    private func run(_ job: Job) -> Outcome {
        guard isCurrent(job) else { return .skipped }
        if let after = job.after, !state.withLock({ $0.written[after.key, default: Int.min] >= after.generation }) {
            return .waiting
        }
        let encoded: Encoded
        do {
            encoded = try job.encode()
        } catch {
            return .failed("\(error)")
        }
        switch encoded {
        case .overShare(let bytes):
            return .overShare(bytes: bytes)
        case .blob(let blob):
            // Checked again: a cancel may have come while this encoded.
            return state.withLock { state -> Outcome in
                guard !state.cancelled, state.written[job.key, default: Int.min] < job.generation else {
                    return .skipped
                }
                guard (job.suite ?? suite).write(blob, forKey: job.key) else {
                    return .refused(bytes: blob?.count ?? 0)
                }
                state.written[job.key] = job.generation
                return blob.map { .written(bytes: $0.count) } ?? .removed
            }
        }
    }

    private func isCurrent(_ job: Job) -> Bool {
        state.withLock { !$0.cancelled && $0.written[job.key, default: Int.min] < job.generation }
    }

    /// Returns once every write handed over so far is done.
    func wait() { queue.sync {} }

    /// Drops every write not yet made, and every later one, then waits for the one in flight.
    func cancel() {
        state.withLock { $0.cancelled = true }
        wait()
    }

    var isCancelled: Bool { state.withLock { $0.cancelled } }
}
