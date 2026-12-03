//
//  ProcessExit.swift
//  BrowserCore
//
//  Waiting, a bounded time, for another process to end. WebKit's GPU process keeps one shader
//  cache for every profile, Guest and private tab, in memory and in
//  `Library/Caches/com.apple.WebKit.GPU`, and a page that times its compiles can tell what the
//  previous person's pages compiled. A profile leave ends WebKit's web content processes, waits
//  here for the GPU process to end with them, and only then removes the folder, so the next
//  profile starts with a new process and an empty cache
//  (docs/bugs/2026-12-01-profile-switch-old-audio.md). WebKit says nothing when the process ends,
//  so the app asks at an interval.
//

public enum ProcessExit {
    public enum Outcome: Equatable, Sendable {
        /// The process had ended, this long after the wait began (zero when it had already gone).
        case ended(after: Duration)
        /// The process still ran when `limit` had passed.
        case stillRunning
    }

    /// Asks `isRunning` until it says no or `limit` has passed, sleeping `interval` on `clock`
    /// between two questions. Runs on the caller's actor, so `isRunning` may read the caller's
    /// state (the app asks WebKit's process pool on the main actor).
    nonisolated(nonsending) public static func wait<C: Clock>(
        limit: Duration, interval: Duration, clock: C, isRunning: () -> Bool
    ) async -> Outcome where C.Duration == Duration {
        let start = clock.now
        while isRunning() {
            guard start.duration(to: clock.now) < limit else { return .stillRunning }
            try? await clock.sleep(for: interval)
        }
        return .ended(after: start.duration(to: clock.now))
    }
}

/// Which GPU process a profile leave waits for, from what each process pool of the old profile's
/// web views says (`_gpuProcessIdentifier`, 0 for a pool that used none). WebKit runs one GPU
/// process for the app, so any pool that names one names it.
public enum LeaveGPUProcess: Equatable, Sendable {
    /// No web view ran since the last leave: nothing to wait for.
    case noPages
    /// Pages ran, yet no pool named a GPU process. Every page draws through it, so the app asked
    /// pools its pages did not run in: on 2026-12-04 it asked WebKit's `_sharedProcessPool`, waited
    /// for nothing ("ended 0 ms") and the next profile compiled the old one's program warm. Never
    /// taken as "ended".
    case unnamed(pools: Int)
    /// The process to wait for.
    case running(pid: Int32)

    public init(poolAnswers: [Int32]) {
        if poolAnswers.isEmpty {
            self = .noPages
        } else if let pid = poolAnswers.first(where: { $0 > 0 }) {
            self = .running(pid: pid)
        } else {
            self = .unnamed(pools: poolAnswers.count)
        }
    }
}
