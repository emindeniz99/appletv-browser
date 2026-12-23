//
//  DashSegments.swift
//  BrowserCore
//
//  Where a DASH representation's segments are: a `SegmentTemplate` counted by `$Number$` or timed by
//  `$Time$` and a `SegmentTimeline`, a `SegmentList`, or one file with an index (`SegmentIndex`).
//  Segments are handed out one at a time and counted, so a manifest that names a billion of them
//  costs nothing before it is refused.
//

import Foundation

/// One segment of a representation's media playlist.
struct DashSegment: Equatable, Sendable {
    var address: String
    var range: DashByteRange?
    var duration: Double
    /// Nothing here: a hole in the timeline, named by the segment before it (`EXT-X-GAP`).
    var isGap = false
}

/// A `SegmentTemplate` address: its text around the identifiers it fills in (ISO/IEC 23009-1,
/// 5.3.9.4.4), read once. Every address a template makes, a segment's or an initialization
/// section's, is bounded here, before any of it is written out: a page's manifest can name an id of
/// 8 KB hundreds of times in one template, for each of 400 representations
/// (docs/bugs/2026-12-23-dash-initialization-uses-up-memory.md).
struct DashTemplate: Equatable, Sendable {
    /// The longest address the converter writes, in bytes.
    static let maxAddressBytes = 8192

    private enum Part: Equatable, Sendable {
        case text(String)
        case number(width: Int)
        case time(width: Int)
    }

    /// No two texts side by side, so there are few parts however the template is cut up.
    private var parts: [Part] = []

    /// Throws `unreadable` for an identifier the converter does not know, `tooLarge` when the address
    /// could pass `maxAddressBytes` with the longest numbers.
    init(_ template: String, id: String?, bandwidth: Int64?) throws(DashRefusal) {
        var text = ""
        var longest = 0
        func grow(by bytes: Int) throws(DashRefusal) {
            longest += bytes
            guard longest <= Self.maxAddressBytes else { throw .tooLarge }
        }
        func add(_ more: some StringProtocol) throws(DashRefusal) {
            try grow(by: more.utf8.count)
            text += more
        }
        func add(_ part: Part, width: Int) throws(DashRefusal) {
            // An Int64 with its sign has at most 20 digits.
            try grow(by: max(width, 20))
            if !text.isEmpty { parts.append(.text(text)) }
            text = ""
            parts.append(part)
        }
        // Between dollar signs: every second piece is an identifier, an empty one is a "$".
        let pieces = template.split(separator: "$", omittingEmptySubsequences: false)
        guard pieces.count % 2 == 1 else { throw .unreadable }
        for (index, piece) in pieces.enumerated() {
            if index % 2 == 0 {
                try add(piece)
                continue
            }
            if piece.isEmpty {
                try add("$")
                continue
            }
            let halves = piece.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
            var width = 1
            if halves.count == 2 {
                // "%0<width>d", or "%d".
                guard halves[1].last == "d" else { throw .unreadable }
                let digits = halves[1].dropLast()
                if !digits.isEmpty {
                    guard digits.first == "0", let given = Int(digits), (0...32).contains(given) else {
                        throw .unreadable
                    }
                    width = given
                }
            }
            switch halves[0] {
            case "Number": try add(.number(width: width), width: width)
            case "Time": try add(.time(width: width), width: width)
            case "RepresentationID" where halves.count == 1:
                guard let id else { throw .unreadable }
                try add(id)
            case "Bandwidth":
                guard let bandwidth else { throw .unreadable }
                try add(Self.padded(bandwidth, width))
            default: throw .unreadable
            }
        }
        if !text.isEmpty { parts.append(.text(text)) }
    }

    /// Whether the address changes with each segment.
    var isPerSegment: Bool { parts.contains { if case .text = $0 { false } else { true } } }

    func address(number: Int64, time: Int64) -> String {
        parts.map { part in
            switch part {
            case .text(let text): text
            case .number(let width): Self.padded(number, width)
            case .time(let width): Self.padded(time, width)
            }
        }
        .joined()
    }

    private static func padded(_ value: Int64, _ width: Int) -> String {
        let digits = String(value)
        return digits.count < width ? String(repeating: "0", count: width - digits.count) + digits : digits
    }
}

/// How a representation's segments are named.
enum DashAddressing: Equatable, Sendable {
    struct Listed: Equatable, Sendable {
        var address: String?
        var range: DashByteRange?
    }

    /// The initialization section: the representation's own file when it has no address.
    struct Initialization: Equatable, Sendable {
        var address: String?
        var range: DashByteRange?
    }

    /// The clock the segments are counted on.
    struct Timing: Equatable, Sendable {
        var timescale: Int64 = 1
        /// `presentationTimeOffset`: the media time the period starts at.
        var offset: Int64 = 0
        var duration: Int64?
        var startNumber: Int64 = 1
        var endNumber: Int64?
        var timeline: [DashTimelineEntry]?
    }

    case template(DashTemplate, Timing, Initialization?)
    case list([Listed], Timing, Initialization?)
    /// One file with an index at `indexRange`, or found from its first bytes.
    case indexed(indexRange: DashByteRange?, offset: Double, Initialization?)
    /// One file, nothing said about its inside: an index for a film, a whole subtitle file.
    case file

    /// The media time the period starts at, in seconds.
    var startOffset: Double {
        switch self {
        case .template(_, let timing, _), .list(_, let timing, _):
            Double(timing.offset) / Double(timing.timescale)
        case .indexed(_, let offset, _): offset
        case .file: 0
        }
    }
}

extension DashAddressing.Timing {
    /// The most segments one representation may have: a day in 1 s segments.
    static let maxSegments = 100_000
    /// A hole in a timeline up to this long (rounding, a dropped frame) is closed by the segment
    /// before it.
    static let smallHole = 1.0

    /// Calls `body` with each segment's number, media time, length in seconds and whether it is a
    /// hole, in order, up to the end of a period of `period` seconds (nil when not known).
    func forEach(
        period: Double?, count listed: Int? = nil,
        _ body: (_ index: Int64, _ time: Int64, _ duration: Double, _ isGap: Bool) throws -> Void
    ) throws {
        if let timeline {
            try forEachTimed(timeline, period: period, count: listed, body)
            return
        }
        guard let duration, duration > 0 else {
            // One segment with no length of its own lasts the whole period.
            guard listed == 1, let period else { throw DashRefusal.unreadable }
            return try body(0, 0, period, false)
        }
        let length = Double(duration) / Double(timescale)
        var count = Int64(listed ?? 0)
        if let period {
            // A leftover under 10 ms is the period's length rounded, not one more segment.
            let whole = ((period - 0.01) / length).rounded(.up)
            guard whole <= Double(Self.maxSegments) || listed != nil else { throw DashRefusal.tooLarge }
            let fits = Int64(max(1, min(whole, Double(Self.maxSegments))))
            count = listed.map { min(Int64($0), fits) } ?? fits
        } else if listed == nil {
            guard let endNumber, endNumber >= startNumber else { throw DashRefusal.unreadable }
            count = try Self.checked((endNumber - startNumber).addingReportingOverflow(1))
        }
        if listed == nil, let endNumber {
            guard endNumber >= startNumber else { throw DashRefusal.unreadable }
            // At most `maxSegments` either way, so the difference cannot overflow the comparison.
            if endNumber - startNumber < count { count = endNumber - startNumber + 1 }
        }
        guard count <= Int64(Self.maxSegments) else { throw DashRefusal.tooLarge }
        for index in 0..<count {
            let start = Double(index) * length
            let left = period.map { $0 - start } ?? length
            let time = try Self.checked(index.multipliedReportingOverflow(by: duration))
            try body(index, try Self.checked(time.addingReportingOverflow(offset)), min(length, left), false)
        }
    }

    private func forEachTimed(
        _ entries: [DashTimelineEntry], period: Double?, count listed: Int?,
        _ body: (_ index: Int64, _ time: Int64, _ duration: Double, _ isGap: Bool) throws -> Void
    ) throws {
        let scale = Double(timescale)
        let end = period.map { Double(offset) + $0 * scale }
        // The segment not handed out yet: the next one's start corrects its length.
        var pending: (index: Int64, time: Int64, duration: Int64)?
        var time: Int64 = 0
        var index: Int64 = 0

        /// Hands out the waiting segment, which ends where the next one starts, and the hole
        /// between them when there is a real one.
        func flush(next: Int64?) throws {
            guard let segment = pending else { return }
            pending = nil
            var length = Double(segment.duration) / scale
            var hole = 0.0
            if let next {
                let distance = Double(next - segment.time) / scale
                guard distance > 0 else { throw DashRefusal.unreadable }
                if distance - length > Self.smallHole { hole = distance - length } else { length = distance }
            }
            try body(segment.index, segment.time, length, false)
            if hole > 0 { try body(segment.index, segment.time, hole, true) }
        }

        for (position, entry) in entries.enumerated() {
            if let start = entry.time { time = start }
            var left = entry.repeats
            // Up to the next entry that says its time, else the period's end.
            let until = left < 0 ? entries.dropFirst(position + 1).first?.time.map(Double.init) ?? end : nil
            if left < 0, until == nil { throw DashRefusal.unreadable }
            while true {
                // Half a tick and 10 ms: the end of the period is written rounded.
                if let until, Double(time) >= until - 0.01 * scale { break }
                if let end, Double(time) >= end - 0.01 * scale { return try flush(next: nil) }
                guard index < Int64(Self.maxSegments) else { throw DashRefusal.tooLarge }
                if let listed, index >= Int64(listed) { return try flush(next: nil) }
                let next = try Self.checked(time.addingReportingOverflow(entry.duration))
                // A segment that ends before the period starts is not part of it.
                if next > offset {
                    try flush(next: time)
                    pending = (index, time, entry.duration)
                }
                index += 1
                time = next
                if left == 0 { break }
                if left > 0 { left -= 1 }
            }
        }
        try flush(next: nil)
    }

    static func checked(_ result: (partialValue: Int64, overflow: Bool)) throws(DashRefusal) -> Int64 {
        guard !result.overflow else { throw .unreadable }
        return result.partialValue
    }
}
