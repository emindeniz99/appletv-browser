//
//  Diagnostics.swift
//  Browser
//
//  A small on-device log of what went wrong (engine, navigation and video failures, storage
//  problems) plus a marker for every launch, so a failure on the Apple TV can be read back
//  afterwards with devicectl (docs/device-checklist.md). It lives in Caches, where tvOS may
//  delete it like any cache, and keeps at most two files of `DiagnosticsLog.maxFileBytes`.
//  Rules for lines and page addresses are DiagnosticsLog in BrowserCore; a private tab's page
//  is never written.
//

import BrowserCore
import Foundation

nonisolated enum Diagnostics {

    /// `Library/Caches/Diagnostics/`, with `wb.log` and the older `wb.1.log`.
    static let folder: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appending(path: "Diagnostics", directoryHint: .isDirectory)

    private static let queue = DispatchQueue(label: "local.appletvbrowser.diagnostics", qos: .utility)

    private static var current: URL? { folder?.appending(path: "wb.log") }
    private static var previous: URL? { folder?.appending(path: "wb.1.log") }

    /// Appends one line; the file write happens off the main thread.
    static func log(_ category: DiagnosticsLog.Category, _ message: String) {
        let line = DiagnosticsLog.line(category, message, at: Date())
        queue.async { append(Data(line.utf8)) }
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
