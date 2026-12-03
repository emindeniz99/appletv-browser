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
//  So the last step of a profile leave ends every web content process, waits for the GPU process
//  to end, and removes the folder; a launch removes it before the first web view.
//

import BrowserCore
import Darwin
import Foundation

@MainActor
enum WebKitProcesses {
    /// How long a leave waits for the GPU process. In the simulator it ended 1 to 3 s after the
    /// last web content process.
    static let gpuExitLimit: Duration = .seconds(5)

    /// The GPU process's own caches folder, which WebKit makes in the app's Caches.
    static var shaderCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "com.apple.WebKit.GPU", directoryHint: .isDirectory)
    }

    /// At launch, before any web view, when no GPU process runs: what the last run compiled goes.
    static func removeShaderCacheAtLaunch() {
        try? FileManager.default.removeItem(at: shaderCache)
    }

    /// The leave's last step (`ProfileLeave.Step.endProcesses`): the old profile's tabs have
    /// closed. Its extensions' background pages stop too, since a page that still runs keeps the
    /// GPU process. The folder goes only once the process has ended: removed under a live
    /// process, the cache would stay in its memory.
    static func endForLeave() async {
        ExtensionHost.stopAllBackgrounds()
        guard let pool = WebKitRuntime.processPool else {
            Diagnostics.log(
                .engine, "WebKit cannot end its processes here; its GPU process and shader cache stay until it ends")
            return
        }
        pool.terminateAllWebContentProcesses()
        let outcome = await ProcessExit.wait(
            limit: gpuExitLimit, interval: .milliseconds(100), clock: ContinuousClock()
        ) { isRunning(pool.gpuProcessIdentifier) }
        switch outcome {
        case .ended(let after):
            try? FileManager.default.removeItem(at: shaderCache)
            let milliseconds = after.components.seconds * 1000 + after.components.attoseconds / 1_000_000_000_000_000
            Diagnostics.log(
                .engine,
                "WebKit's GPU process ended \(milliseconds) ms after the old profile's pages; "
                    + "its shader cache was removed")
        case .stillRunning:
            Diagnostics.log(
                .engine,
                "WebKit's GPU process still ran \(gpuExitLimit) after the old profile's pages; "
                    + "its shader cache stays until it ends")
        }
    }

    /// Whether process `pid` runs. A sandbox may refuse the signal: that answer still means it runs.
    private static func isRunning(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}
