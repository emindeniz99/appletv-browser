//
//  WebKitProcesses.swift
//  Browser
//
//  WebKit runs one GPU process for the whole app, and its shader cache, in memory and in
//  `Library/Caches/com.apple.WebKit.GPU`, is shared by every profile, Guest and private tab. A page
//  that times its WebGL compiles can tell what the previous person's pages compiled: in the tvOS
//  27.2 simulator a program Guest compiled took 28 ms in the default profile after a switch,
//  against 1614 ms the first time, and its source was in the folder's files
//  (docs/bugs/2026-12-01-profile-switch-old-audio.md). WebKit has no setting for that folder. Its
//  GPU process tries to end by itself only when WebKit tells it to prepare for suspension, once,
//  and stays if a web content process's connection is still open then. On the TV it stayed after
//  media (docs/bugs/2026-12-22-gpu-process-outlives-switch-after-media.md).
//
//  So the leave's last step ends every web content process and then the GPU process
//  (`WebKitRuntime.endGPUProcess`), and goes on; the GPU process's end is waited for in the
//  background, at most `gpuExitLimit`, and then the folder goes. Until then no web view
//  is made: the new browser's first page, the extensions' background pages and the PDF reader wait
//  for `ended()`, an extension's page does not open (`isEnding`), and every web view is made by
//  `WebKitRuntime.makeWebView`, which logs one made too early. A launch removes the folder before
//  the first web view.
//

import BrowserCore
import Darwin
import Foundation

@MainActor
enum WebKitProcesses {
    /// How long the GPU process is waited for. Ended by the leave, it is gone in well under a
    /// second; the limit is for a WebKit without that call, where it ends by itself or not at all.
    static let gpuExitLimit: Duration = .seconds(5)

    /// The GPU process's own caches folder, which WebKit makes in the app's Caches.
    static var shaderCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "com.apple.WebKit.GPU", directoryHint: .isDirectory)
    }

    /// The wait for the last profile's GPU process and the folder's removal, while it runs.
    private static var ending: Task<Void, Never>?
    /// Which leave `ending` belongs to: a second switch soon after a first chains a new wait.
    private static var leaves = 0

    /// The process pools of the web views made since the last leave, held weakly: each
    /// configuration has a pool of its own, and a pool that is gone took its processes with it.
    private static var pools: [WeakPool] = []

    private final class WeakPool {
        weak var pool: WebKitProcessPoolProcesses?
        init(_ pool: WebKitProcessPoolProcesses) { self.pool = pool }
    }

    /// True from a profile leave until its GPU process has ended (or `gpuExitLimit` passed) and the
    /// folder is gone: a web view made meanwhile would share the old profile's shader cache.
    private(set) static var isEnding = false

    /// At launch, before any web view, when no GPU process runs: what the last run compiled goes.
    static func removeShaderCacheAtLaunch() {
        try? FileManager.default.removeItem(at: shaderCache)
    }

    /// The leave's last step (`ProfileLeave.Step.endProcesses`): the old profile's tabs have
    /// closed. Its extensions' background pages stop too, since a page that still runs keeps the
    /// GPU process. Ends every web content process, cached and prewarmed ones included, then the
    /// GPU process, and returns; the wait goes on in the background (`ended()`).
    static func beginEnding() {
        ExtensionHost.stopAllBackgrounds()
        let live = pools.compactMap(\.pool)
        pools = []
        // Asked before the processes end: the GPU process is one for the app, and a pool whose
        // pages drew through it names it.
        let gpu = LeaveGPUProcess(poolAnswers: live.map(\.gpuProcessIdentifier))
        // No web view since the last leave, or a WebKit that cannot say which pool one ran in
        // (the bridge's check logs that at launch): nothing of the old profile is known to run.
        if gpu == .noPages { return }
        for pool in live { pool.terminateAllWebContentProcesses() }
        // After the pages' processes: one that still ran would have WebKit start a new GPU process.
        WebKitRuntime.endGPUProcess()
        let leftAt = ContinuousClock.now
        isEnding = true
        leaves += 1
        let leave = leaves
        let previous = ending
        ending = Task {
            // A switch right after another waits for the first one's end.
            await previous?.value
            guard case .running(let pid) = gpu else {
                // Never read as "ended": on 2026-12-04 the leave asked a pool no page ran in, read
                // 0, and the next profile compiled the old one's program from the cache.
                try? FileManager.default.removeItem(at: shaderCache)
                Diagnostics.log(
                    .engine,
                    "None of the old profile's \(live.count) process pools named WebKit's GPU process; it was not "
                        + "waited for, its folder was removed, and what it compiled may stay in its memory")
                if leave == leaves { isEnding = false }
                return
            }
            let outcome = await ProcessExit.wait(
                limit: gpuExitLimit, interval: .milliseconds(100), clock: ContinuousClock()
            ) { isRunning(pid) }
            // Removed in either case. Under a process that still runs this frees the disk but not
            // its memory, and Metal did not mind in the simulator; the log says which it was.
            try? FileManager.default.removeItem(at: shaderCache)
            switch outcome {
            case .ended:
                // From the leave, not from this wait's start: the wait may begin after the switch's
                // other work, when the process has already gone.
                Diagnostics.log(
                    .engine,
                    "WebKit's GPU process ended within \(milliseconds(leftAt.duration(to: .now))) ms of the old "
                        + "profile's pages; its shader cache was removed")
            case .stillRunning:
                Diagnostics.log(
                    .engine,
                    "WebKit's GPU process still ran \(gpuExitLimit) after the old profile's pages; its folder was "
                        + "removed, and what it compiled stays in its memory until it ends")
            }
            // Only the last leave's end opens the way; an earlier one's would open it too soon.
            if leave == leaves { isEnding = false }
        }
    }

    /// Returns once the last profile's GPU process has ended (or `gpuExitLimit` passed) and its
    /// shader cache is removed; at once when no leave is ending.
    static func ended() async {
        await ending?.value
    }

    /// Called by `WebKitRuntime.makeWebView` after each web view: its pool is one the next leave
    /// ends the processes of. Without the bridge part the leave knows no pool and ends nothing.
    static func didMakeWebView(_ webView: WebKitWebView) {
        guard let pool = WebKitRuntime.processPool(of: webView) else { return }
        pools.removeAll { $0.pool == nil || $0.pool === pool }
        pools.append(WeakPool(pool))
    }

    /// Called by `WebKitRuntime.makeWebView` before each web view. One made while the old
    /// profile's GPU process is still ending is a bug: every path that makes one waits for
    /// `ended()`. It is logged, and the folder goes now, so at least nothing of the old profile is
    /// read from disk.
    static func willMakeWebView(for owner: String) {
        guard isEnding else { return }
        Diagnostics.log(
            .engine,
            "A web view (\(owner)) was made before WebKit's GPU process of the old profile had ended; "
                + "its shader cache was removed under it")
        try? FileManager.default.removeItem(at: shaderCache)
    }

    private static func milliseconds(_ duration: Duration) -> Int64 {
        duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
    }

    /// Whether process `pid` runs. A sandbox may refuse the signal: that answer still means it runs.
    private static func isRunning(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}

extension WebKitRuntime {
    /// Ends WebKit's GPU process, the app's only one, on WebKit's own idle-exit path (no crash is
    /// counted; the next page starts a new one). `WKContextTerminateGPUProcess` is C SPI that
    /// ignores its argument; WebKit's source uses it for tests. Without it the process may stay
    /// after the leave, and the log says so.
    static func endGPUProcess() {
        typealias Terminate = @convention(c) (UnsafeRawPointer?) -> Void
        // RTLD_DEFAULT: a web view ran, so WebKit is loaded.
        guard let end = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "WKContextTerminateGPUProcess") else {
            Diagnostics.log(
                .engine, "WKContextTerminateGPUProcess is missing: WebKit's GPU process ends by itself or not at all")
            return
        }
        unsafeBitCast(end, to: Terminate.self)(nil)
    }
}
