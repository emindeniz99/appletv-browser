//
//  DiagnosticsLog.swift
//  BrowserCore
//
//  The rules of the on-device diagnostics log: what a line looks like, when the file rotates,
//  and how a page address is written, so a private tab never leaves one behind. The app writes
//  the file (Diagnostics).
//

import Foundation

public enum DiagnosticsLog {
    /// One file holds this much before it becomes the old file; with the old one the log takes
    /// at most twice this.
    public static let maxFileBytes = 128 * 1024
    /// A message longer than this is cut, so one runaway error cannot fill the file.
    public static let maxMessageLength = 400

    public enum Category: String, Sendable {
        case launch, engine, navigation, video, storage, memory, input, remote
    }

    /// `2026-11-07T03:12:45Z video Native player failed: ...`, one line, ending in a newline.
    public static func line(_ category: Category, _ message: String, at date: Date) -> String {
        var text = message.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        if text.count > maxMessageLength { text = String(text.prefix(maxMessageLength)) + "…" }
        return "\(date.formatted(.iso8601)) \(category.rawValue) \(text)\n"
    }

    /// Whether the current file must become the old one before `adding` more bytes.
    public static func shouldRotate(currentBytes: Int, adding: Int) -> Bool {
        currentBytes > 0 && currentBytes + adding > maxFileBytes
    }

    /// A page address as the log may keep it: scheme, host and path, never the query or the
    /// fragment (they carry search terms and tokens), and nothing at all for a private tab.
    public static func page(_ url: URL?, isPrivate: Bool) -> String {
        if isPrivate { return "(private tab)" }
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "-" }
        var kept = URLComponents()
        kept.scheme = components.scheme
        kept.host = components.host
        kept.port = components.port
        kept.path = components.path
        return kept.string ?? "-"
    }
}
