import Darwin

/// The CPU time the calling thread spends in `body`. A starved machine stretches wall time (a CI
/// runner gave 33.8 s to a task that did nothing while the suites around it ran in parallel,
/// 2026-12-17), but not the CPU time the work itself takes, so a bound on the work's cost holds it
/// here. Work `body` hands to other threads is not counted: use it for work done in place.
func threadCPUTime(_ body: () throws -> Void) rethrows -> Duration {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try body()
    return .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
}
