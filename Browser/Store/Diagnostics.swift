//
//  Diagnostics.swift
//  Browser
//
//  A small on-device log of what went wrong (engine, navigation and video failures, storage
//  problems) plus a marker for every launch, so a failure on the Apple TV can be read back
//  afterwards with devicectl (docs/device-checklist.md). It lives in Caches, where tvOS may
//  delete it like any cache, and keeps at most two files of `DiagnosticsLog.maxFileBytes`.
//  Rules for lines and page addresses are DiagnosticsLog in BrowserCore; a private tab's page
//  is never written. A line that names an address carries the active profile's place, so a phone
//  of another profile reads it without the address (`DiagnosticsReader`, PhoneDiagnostics).
//

import BrowserCore
import Foundation
import Synchronization

nonisolated enum Diagnostics {

    /// `Library/Caches/Diagnostics/`, with `wb.log` and the older `wb.1.log`.
    static let folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appending(path: "Diagnostics", directoryHint: .isDirectory)

    private static let queue = DispatchQueue(label: "Browser.diagnostics", qos: .utility)

    private static var current: URL? { folder?.appending(path: "wb.log") }
    private static var previous: URL? { folder?.appending(path: "wb.1.log") }

    /// Appends one line; the file write happens off the main thread.
    static func log(_ category: DiagnosticsLog.Category, _ message: String) {
        let line = DiagnosticsLog.line(category, message, at: Date(), profile: profilePlace.withLock { $0 })
        queue.async { append(Data(line.utf8)) }
    }

    /// A line that tells the site without an address in it, nothing at all for a private tab: only
    /// YouTube has SponsorBlock's segments, and their times name the video
    /// (docs/bugs/2026-12-23-log-names-a-private-tabs-video.md). Every Guest tab is private.
    static func log(_ category: DiagnosticsLog.Category, isPrivate: Bool, _ message: @autoclosure () -> String) {
        if !isPrivate { log(category, message()) }
    }

    /// The active profile's place (`Profiles.number(of:)`), which a line naming an address
    /// carries; nil until a profile opens. Set by `Profiles` on the main thread, read by any.
    private static let profilePlace = Mutex<Int?>(nil)

    static func setProfilePlace(_ place: Int) {
        profilePlace.withLock { $0 = place }
    }

    /// Both files' text, the old one first, for a phone (PhoneDiagnostics).
    static func read() async -> String {
        await withCheckedContinuation { continuation in
            queue.async {
                let text = [previous, current].compactMap { url in
                    url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                }
                continuation.resume(returning: text.joined())
            }
        }
    }

    /// The bytes both files take, for Settings.
    static func size() async -> Int {
        await withCheckedContinuation { continuation in
            queue.async {
                let sizes = [current, previous].compactMap { url in
                    url.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int }
                }
                continuation.resume(returning: sizes.reduce(0, +))
            }
        }
    }

    static func clear() async {
        await withCheckedContinuation { continuation in
            queue.async {
                for url in [current, previous].compactMap({ $0 }) { try? FileManager.default.removeItem(at: url) }
                continuation.resume()
            }
        }
    }

    // MARK: Crash marker

    /// `running.json` next to the log while the app is in front (`RunMarker`).
    private static var marker: URL? { folder?.appending(path: "running.json") }

    /// At launch: logs a marker the previous run left behind, then writes this run's.
    static func startRun(build: String) {
        let now = Date()
        queue.async {
            let left = marker.flatMap { try? Data(contentsOf: $0) }
            if let line = RunMarker.previousRunLine(left) {
                append(Data(DiagnosticsLog.line(.launch, line, at: now).utf8))
            }
            writeMarker(RunMarker.contents(inFront: now, build: build))
        }
    }

    /// The app came to the front again.
    static func runInFront(build: String) {
        let data = RunMarker.contents(inFront: Date(), build: build)
        queue.async { writeMarker(data) }
    }

    /// The app went to the background (or quits): the run ended cleanly so far. Waits for the
    /// file, because the app may be suspended as soon as this returns.
    static func runLeftFront() {
        queue.sync {
            if let marker { try? FileManager.default.removeItem(at: marker) }
        }
    }

    private static func writeMarker(_ data: Data) {
        guard let folder, let marker else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: marker, options: .atomic)
    }

    private static func append(_ data: Data) {
        guard let folder, let current, let previous else { return }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = (try? files.attributesOfItem(atPath: current.path)[.size] as? Int) ?? 0
        if DiagnosticsLog.shouldRotate(currentBytes: size, adding: data.count) {
            try? files.removeItem(at: previous)
            try? files.moveItem(at: current, to: previous)
        }
        if let handle = try? FileHandle(forWritingTo: current) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: current)
        }
    }
}
