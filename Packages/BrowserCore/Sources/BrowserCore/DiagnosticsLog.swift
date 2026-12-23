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

extension DiagnosticsLog {
    /// A userscript or an extension in a line about a tab it ran in: a script made for one site
    /// names that site, so a private tab's line has no name.
    public static func addOn(_ kind: AddOnKind, _ name: String, isPrivate: Bool) -> String {
        switch (kind, isPrivate) {
        case (.userscript, false): "Userscript \(name)"
        case (.userscript, true): "A userscript in a private tab"
        case (.addOnExtension, false): "Extension \(name)"
        case (.addOnExtension, true): "An extension in a private tab"
        }
    }

    public enum AddOnKind: Sendable { case userscript, addOnExtension }

    /// A system error: its domain and code, and for a normal tab its text too. The text can hold the
    /// host ("…a server that is pretending to be “shop.example”…", a certificate's error).
    public static func failure(_ error: NSError, isPrivate: Bool) -> String {
        "\(error.domain) \(error.code)" + (isPrivate ? "" : " \(error.localizedDescription)")
    }
}

extension DiagnosticsLog {
    /// A path segment longer than this (its extension apart) is written as "…": a stream's path
    /// carries signed tokens and film titles as often as `master.m3u8`.
    public static let maxStreamSegment = 16
    /// How many captured streams a line names, newest first, so it stays under
    /// `maxMessageLength`.
    public static let streamsNamed = 3

    /// A media address as the log may keep it: scheme, host and path, as `page` cuts a page, with
    /// every path segment that could be a token written as "…": one whose name is longer than
    /// `maxStreamSegment`, or with a character other than a letter, digit, `.`, `-` or `_` (`=`,
    /// `;`, `,`, `%`, `~`, `+`). A short plain extension stays, so the kind still shows:
    /// `https://cdn.example/hls/…/master.m3u8`.
    public static func stream(_ url: URL) -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "-" }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        let segments = components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map {
            segment -> String in
            let text = String(segment)
            let dot = text.lastIndex(of: ".")
            let name = dot.map { String(text[..<$0]) } ?? text
            let ext = dot.map { String(text[$0...]) } ?? ""
            let extKept = ext.count <= 6 && ext.unicodeScalars.allSatisfy(allowed.contains)
            let nameKept = name.count <= maxStreamSegment && name.unicodeScalars.allSatisfy(allowed.contains)
            return nameKept && extKept ? text : "…" + (extKept ? ext : "")
        }
        var kept = URLComponents()
        kept.scheme = components.scheme
        kept.host = components.host
        kept.port = components.port
        return (kept.string ?? "-") + segments.joined(separator: "/")
    }

    /// The tab's captured streams for a line of the log: how many, and the newest
    /// `streamsNamed` by kind and `stream` address, newest first; "(private tab)" for a private
    /// tab, which names none. `Captured streams: 4, newest first manifest https://a.example/…`.
    public static func streams(_ capture: StreamCapture, isPrivate: Bool) -> String {
        if isPrivate { return "Captured streams: (private tab)" }
        let named = capture.recent(streamsNamed)
        guard !named.isEmpty else { return "Captured streams: none" }
        let list = named.map { "\($0.kind.rawValue) \(stream($0.url))" }.joined(separator: ", ")
        return "Captured streams: \(capture.entries.count), newest first \(list)"
    }
}
