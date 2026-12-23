//
//  SegmentIndex.swift
//  BrowserCore
//
//  Reads the `sidx` boxes (ISO/IEC 14496-12, Segment Index Box) of an on-demand DASH file: one file
//  per representation, whose segments the manifest does not list. A box lists its segments' sizes and
//  lengths, or further `sidx` boxes (a hierarchical index: all of them at the front of the file, or
//  each before its own segments). The file is a stranger's: every offset is checked against
//  overflow, and the boxes, their depth, the requests and the segments are bounded.
//

import Foundation

/// The first and last byte of a part of a file, as HTTP and DASH write a range.
struct DashByteRange: Equatable, Sendable {
    var first: Int64
    var last: Int64
    var length: Int64 { last - first + 1 }

    /// Nil when `last` is before `first`, or a length would not fit.
    init?(first: Int64, last: Int64) {
        guard first >= 0, last >= first, last < Int64.max else { return nil }
        self.first = first
        self.last = last
    }

    /// `"0-864"`.
    init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, let first = Int64(parts[0]), let last = Int64(parts[1]) else { return nil }
        self.init(first: first, last: last)
    }
}

/// One file's segments as its index names them.
struct SegmentIndex: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        var range: DashByteRange
        var duration: Double
    }

    /// The initialization section: everything up to the end of the `moov` box.
    var initialization: DashByteRange
    var entries: [Entry]

    /// The bytes of a file from an offset, at most `count` of them; fewer only at the file's end.
    typealias Read = (_ offset: Int64, _ count: Int) async throws -> Data

    /// How much one request reads: an index of a film is 1 to 50 KB, and the boxes of a
    /// hierarchical one often follow each other.
    static let window = 64 * 1024
    static let maxRequests = 256
    static let maxBoxes = 4096
    static let maxDepth = 8
    /// An index box holds at most 65,535 references of 12 bytes.
    static let maxBoxBytes = 1024 * 1024

    /// Reads a file's index. `indexRange` and `initialization` are the manifest's, each nil when
    /// it gives none: the index is then found from the file's first bytes.
    static func read(
        indexRange: DashByteRange?, initialization: DashByteRange?, maxEntries: Int, read: @escaping Read
    ) async throws -> SegmentIndex {
        var reader = Reader(maxEntries: maxEntries, read: read)
        var header = initialization
        var offset = indexRange?.first ?? 0
        // The boxes before the index: `ftyp`, `moov`, `free`, `styp`. Media before an index means
        // there is none to play by.
        var box = try await reader.box(at: offset)
        var passed = 0
        while box.type != "sidx" {
            passed += 1
            guard passed <= 32, box.type != "mdat", box.type != "moof", box.end > offset else {
                throw DashRefusal.unreadable
            }
            if box.type == "moov", header == nil { header = DashByteRange(first: 0, last: box.end - 1) }
            offset = box.end
            box = try await reader.box(at: offset)
        }
        if header == nil, let indexRange, indexRange.first > 0 {
            header = DashByteRange(first: 0, last: indexRange.first - 1)
        }
        guard let header else { throw DashRefusal.unreadable }
        try await reader.collect(box, at: offset, depth: 0)
        guard !reader.entries.isEmpty else { throw DashRefusal.unreadable }
        return SegmentIndex(initialization: header, entries: reader.entries)
    }

    private struct Box {
        var type: String
        /// Where its content starts, and the first byte after it.
        var content: Int64
        var end: Int64
    }

    private struct Reader {
        let maxEntries: Int
        let read: Read
        var entries: [Entry] = []
        private var windowStart: Int64 = 0
        private var windowBytes: [UInt8] = []
        private var requests = 0
        private var boxes = 0

        init(maxEntries: Int, read: @escaping Read) {
            self.maxEntries = maxEntries
            self.read = read
        }

        /// `count` bytes at `offset`, from the bytes already read when they are there.
        private mutating func bytes(at offset: Int64, count: Int) async throws -> ArraySlice<UInt8> {
            let (end, overflows) = offset.addingReportingOverflow(Int64(count))
            guard !overflows, offset >= 0, count <= SegmentIndex.maxBoxBytes else { throw DashRefusal.unreadable }
            if offset < windowStart || end > windowStart + Int64(windowBytes.count) {
                requests += 1
                guard requests <= SegmentIndex.maxRequests else { throw DashRefusal.tooLarge }
                windowBytes = Array(try await read(offset, max(count, SegmentIndex.window)))
                windowStart = offset
                guard windowBytes.count >= count else { throw DashRefusal.unreadable }
            }
            let from = Int(offset - windowStart)
            return windowBytes[from..<from + count]
        }

        private static func number(_ bytes: ArraySlice<UInt8>, _ offset: Int, _ count: Int) -> UInt64 {
            let start = bytes.startIndex + offset
            return bytes[start..<start + count].reduce(0) { $0 << 8 | UInt64($1) }
        }

        mutating func box(at offset: Int64) async throws -> Box {
            boxes += 1
            guard boxes <= SegmentIndex.maxBoxes else { throw DashRefusal.tooLarge }
            let header = try await bytes(at: offset, count: 8)
            let type = String(decoding: header.dropFirst(4), as: UTF8.self)
            var size = Self.number(header, 0, 4)
            var content = offset + 8
            if size == 1 {
                size = Self.number(try await bytes(at: content, count: 8), 0, 8)
                content += 8
            }
            // Size 0 runs to the file's end: nothing follows it.
            guard let length = Int64(exactly: size), length >= content - offset else { throw DashRefusal.unreadable }
            let (end, overflows) = offset.addingReportingOverflow(length)
            guard !overflows else { throw DashRefusal.unreadable }
            return Box(type: type, content: content, end: end)
        }

        /// Adds what the `sidx` box at `offset` lists, its child boxes read in turn.
        mutating func collect(_ box: Box, at offset: Int64, depth: Int) async throws {
            guard box.type == "sidx", depth <= SegmentIndex.maxDepth else { throw DashRefusal.unreadable }
            let length = box.end - box.content
            guard length <= Int64(SegmentIndex.maxBoxBytes) else { throw DashRefusal.tooLarge }
            // A copy: reading a child box replaces the window.
            let body = ArraySlice(Array(try await bytes(at: box.content, count: Int(length))))
            guard body.count >= 24 else { throw DashRefusal.unreadable }
            let isLong = body[0] != 0
            let timescale = Self.number(body, 8, 4)
            // Version, flags, reference ID and timescale; the earliest time and the first offset.
            let table = isLong ? 32 : 24
            guard timescale > 0, body.count >= table else { throw DashRefusal.unreadable }
            let firstOffset = isLong ? Self.number(body, 20, 8) : Self.number(body, 16, 4)
            let count = Int(Self.number(body, table - 2, 2))
            guard body.count >= table + count * 12, let start = Int64(exactly: firstOffset) else {
                throw DashRefusal.unreadable
            }
            var next = box.end.addingReportingOverflow(start)
            for index in 0..<count {
                guard !next.overflow else { throw DashRefusal.unreadable }
                let from = next.partialValue
                let reference = Self.number(body, table + index * 12, 4)
                let size = Int64(reference & 0x7FFF_FFFF)
                let duration = Self.number(body, table + index * 12 + 4, 4)
                next = from.addingReportingOverflow(size)
                guard !next.overflow else { throw DashRefusal.unreadable }
                if reference & 0x8000_0000 != 0 {
                    try await collect(self.box(at: from), at: from, depth: depth + 1)
                } else {
                    guard entries.count < maxEntries else { throw DashRefusal.tooLarge }
                    guard let range = DashByteRange(first: from, last: next.partialValue - 1) else {
                        throw DashRefusal.unreadable
                    }
                    entries.append(Entry(range: range, duration: Double(duration) / Double(timescale)))
                }
            }
        }
    }
}
