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
