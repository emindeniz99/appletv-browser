//
//  BookmarkUploads.swift
//  BrowserRemote
//
//  A bookmark file on its way from the phone (docs/remote.md, Bookmarks on the phone). A message
//  carries at most 16 KB, so the phone sends a file in parts: `{"t":"import","id","seq","data",
//  "last"}`, `seq` counting from 0. The server puts them together here, one file per session, and
//  hands the app the whole text only (`RemoteCommand.BookmarkTransfer.file`); the app reads it.
//  A file larger than `maxBytes`, a part out of order, or a pause longer than `timeout` ends the
//  upload, and the phone hears once why. At most `maxAtOnce` sessions upload at a time, so the
//  memory this takes is bounded whatever the phones send.
//

import Foundation

public struct BookmarkUploads: Sendable {
    public struct Part: Sendable, Equatable {
        public var id: String
        public var seq: Int
        public var data: String
        public var last: Bool

        public init(id: String, seq: Int, data: String, last: Bool) {
            self.id = id
            self.seq = seq
            self.data = data
            self.last = last
        }
    }

    /// The largest file, in UTF-8 bytes. The phone leaves out the icons a browser's export may
    /// carry before it sends; a profile's 1,500 bookmarks take about 330 KB.
    public static let maxBytes = 1024 * 1024
    public static let maxAtOnce = 2
    /// Seconds a part may take after the one before.
    public static let timeout = 30.0
    /// An upload's id: what the phone names it by, 1 to 32 letters, digits, `-` or `_`.
    public static let maxID = 32

    /// The `code` of `{"t":"import","op":"failed"}`.
    public enum Failure {
        public static let tooLarge = "import-too-large"
        /// A part missing, out of order or late: the phone may start again.
        public static let broken = "import-failed"
        /// Two other phones are uploading.
        public static let busy = "busy"
    }

    public enum Outcome: Sendable, Equatable {
        /// More parts to come, or a part of an upload that already failed (the phone was told).
        case waiting
        case complete(String)
        /// The upload ended; the phone hears this code once.
        case failed(String)
    }

    private struct Upload {
        var id: String
        var next = 0
        var bytes = 0
        var text = ""
        var last: Double
    }

    private var open: [Int: Upload] = [:]
    /// Each session's last failed upload: its later parts are dropped without another answer.
    private var failed: [Int: String] = [:]

    public init() {}

    /// Uploads in progress, for tests.
    public var count: Int { open.count }

    public mutating func receive(_ part: Part, from client: Int, now: Double) -> Outcome {
        open = open.filter { now - $0.value.last < Self.timeout }
        if part.seq == 0 {
            // A new file from this session replaces the one it was sending.
            open[client] = nil
            failed[client] = nil
            guard open.count < Self.maxAtOnce else { return fail(client, part.id, Failure.busy) }
            open[client] = Upload(id: part.id, last: now)
        }
        if failed[client] == part.id { return .waiting }
        guard var upload = open[client], upload.id == part.id, upload.next == part.seq else {
            return fail(client, part.id, Failure.broken)
        }
        upload.bytes += part.data.utf8.count
        guard upload.bytes <= Self.maxBytes else { return fail(client, part.id, Failure.tooLarge) }
        upload.text += part.data
        upload.next += 1
        upload.last = now
        if part.last {
            open[client] = nil
            return .complete(upload.text)
        }
        open[client] = upload
        return .waiting
    }

    /// The session closed.
    public mutating func forget(_ client: Int) {
        open[client] = nil
        failed[client] = nil
    }

    private mutating func fail(_ client: Int, _ id: String, _ code: String) -> Outcome {
        open[client] = nil
        failed[client] = id
        return .failed(code)
    }

    /// `value` as an upload's id, or nil.
    public static func id(_ value: Any?) -> String? {
        guard let id = value as? String, (1...maxID).contains(id.count),
            id.unicodeScalars.allSatisfy({
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_")
            })
        else { return nil }
        return id
    }
}

/// What the phone hears about its bookmarks: `notice` codes for the favourite edits, and the
/// `code` of an `import` that failed. Each has a sentence in the panel (`PanelStringsTests`).
public enum BookmarkNotice {
    /// Done: the page on screen is a favourite now. A `warn: false` notice.
    public static let added = "favorite-added"
    /// The page on screen was a favourite already. A `warn: false` notice.
    public static let exists = "favorite-exists"
    /// The bookmarks' share of the TV's storage is full (`DefaultsBudget.bookmarks`).
    public static let full = "bookmarks-full"
    /// Guest keeps no bookmarks: nothing is added, changed, imported or exported there.
    public static let guest = "guest-bookmarks"
    /// The file held no web address.
    public static let empty = "import-empty"
    /// Add came for a file the TV no longer holds (too late, another profile, a new file).
    public static let gone = "import-gone"

    /// Every code here and in `BookmarkUploads.Failure`.
    public static let all = [
        added, exists, full, guest, empty, gone, BookmarkUploads.Failure.tooLarge, BookmarkUploads.Failure.broken,
    ]
}
