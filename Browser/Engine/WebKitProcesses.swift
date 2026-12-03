//
//  WebKitProcesses.swift
//  Browser
//
//  WebKit runs one GPU process for the whole app, and its shader cache, in memory and in
//  `Library/Caches/com.apple.WebKit.GPU`, is shared by every profile, Guest and private tab. A page
//  that times its WebGL compiles can tell what the previous person's pages compiled: in the tvOS
//  27.2 simulator a program Guest compiled took 28 ms in the default profile after a switch,
//  against 1614 ms the first time, and its source was in the folder's files
//  (docs/bugs/2026-12-01-profile-switch-old-audio.md). WebKit has no setting for that folder and no
//  call that ends its GPU process; the process ends by itself once no web content process needs it,
//  and a web content process can outlive its page in WebKit's process cache.
//
//  So the leave's last step ends every web content process and goes on; the GPU process is waited
//  for in the background, at most `gpuExitLimit`, and then the folder goes. Until then no web view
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
    /// How long the GPU process is waited for. In the simulator it ended 1 to 3 s after the last
    /// web content process.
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

    /// True from a profile leave until its GPU process has ended (or `gpuExitLimit` passed) and the
    /// folder is gone: a web view made meanwhile would share the old profile's shader cache.
    private(set) static var isEnding = false

    /// At launch, before any web view, when no GPU process runs: what the last run compiled goes.
    static func removeShaderCacheAtLaunch() {
        try? FileManager.default.removeItem(at: shaderCache)
    }

    /// The leave's last step (`ProfileLeave.Step.endProcesses`): the old profile's tabs have
    /// closed. Its extensions' background pages stop too, since a page that still runs keeps the
    /// GPU process. Ends every web content process, cached and prewarmed ones included, and
    /// returns; the wait goes on in the background (`ended()`).
    static func beginEnding() {
        ExtensionHost.stopAllBackgrounds()
        guard let pool = WebKitRuntime.processPool else {
            Diagnostics.log(
                .engine, "WebKit cannot end its processes here; its GPU process and shader cache stay until it ends")
            return
        }
        pool.terminateAllWebContentProcesses()
        isEnding = true
        leaves += 1
        let leave = leaves
        let previous = ending
        ending = Task {
            // A switch right after another waits for the first one's end.
            await previous?.value
            let outcome = await ProcessExit.wait(
                limit: gpuExitLimit, interval: .milliseconds(100), clock: ContinuousClock()
            ) { isRunning(pool.gpuProcessIdentifier) }
            // Removed in either case. Under a process that still runs this frees the disk but not
            // its memory, and Metal did not mind in the simulator; the log says which it was.
            try? FileManager.default.removeItem(at: shaderCache)
            switch outcome {
            case .ended(let after):
                Diagnostics.log(
                    .engine,
                    "WebKit's GPU process ended \(milliseconds(after)) ms after the old profile's pages; "
                        + "its shader cache was removed")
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
