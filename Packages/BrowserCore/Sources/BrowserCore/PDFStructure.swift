//
//  PDFStructure.swift
//  BrowserCore
//
//  A look at a downloaded PDF's structure before CoreGraphics parses it (docs/engine.md, PDFs). In
//  the tvOS 27.2 simulator CoreGraphics stops the app, inside `CGPDFDocumentCreateWithProvider`,
//  for a file it cannot make a document of (2026-11-15), where macOS answers nil. This check keeps
//  the broken files seen to do that away from it: a header and nothing usable, a header and zeros,
//  a trailer with no root, and those with `/Root` or `/Catalog` only in a comment.
//
//  It is a filter for broken files, not a defence: anyone who writes a file to stop the app can
//  give it a real trailer and catalog. What keeps a page from feeding one to CoreGraphics is that
//  the reader opens only after the user chooses Open PDF, and that a file which stopped the app is
//  not opened again in that tab (`PDFOpening`).
//
//  The file is read as PDF's lexer reads it, without a parser: comments (`%` to the end of the
//  line), literal strings and stream data are skipped, so a word inside them counts for nothing.
//  What must remain: `startxref` and an offset, a trailer (the `trailer` keyword or a
//  cross-reference stream, `/Type /XRef`), a `/Root N G R` reference, and an object `N G obj`
//  that is a `/Type /Catalog`. A catalog inside a compressed object stream (`/Type /ObjStm`, PDF
//  1.5 and later) cannot be seen without inflating the stream, so a file with object streams
//  passes with its root reference alone. The offset itself is not checked: CoreGraphics rebuilds
//  a wrong one.
//

import Foundation

public enum PDFStructure {
    public enum Verdict: Equatable, Sendable {
        case ok
        /// No `startxref` followed by an offset (a file cut before its end, or not a PDF).
        case noStartXref
        /// Neither a `trailer` dictionary nor a cross-reference stream.
        case noTrailer
        /// No `/Root N G R` outside comments, strings and streams.
        case noRoot
        /// The root names no object that is a catalog, and no object stream could hold it.
        case noCatalog
    }

    public static func check(_ data: Data) -> Verdict {
        var scan = Scan()
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            scan.run(base, count: raw.count)
        }
        guard scan.startXref != nil else { return .noStartXref }
        guard scan.hasTrailer else { return .noTrailer }
        guard !scan.roots.isEmpty else { return .noRoot }
        guard scan.hasObjectStreams || scan.roots.contains(where: scan.catalogs.contains) else { return .noCatalog }
        return .ok
    }

    /// One pass over the bytes, keeping the last three tokens.
    private struct Scan {
        enum Kind: Equatable { case int, name, keyword, other }
        struct Token {
            var kind: Kind
            var start: Int
            var end: Int
            var value: Int
        }

        var startXref: Int?
        var hasTrailer = false
        var hasObjectStreams = false
        var roots: [Int] = []
        var catalogs: Set<Int> = []
        private var object: Int?
        private var t1: Token?
        private var t2: Token?
        private var t3: Token?
        private var bytes: UnsafePointer<UInt8>!

        private static let endstream = Array("endstream".utf8)

        mutating func run(_ base: UnsafePointer<UInt8>, count n: Int) {
            bytes = base
            var i = 0
            while i < n {
                let c = base[i]
                if Self.isWhite(c) {
                    i += 1
                    continue
                }
                switch c {
                case 0x25:  // % comment, to the end of the line
                    while i < n, base[i] != 0x0A, base[i] != 0x0D { i += 1 }
                case 0x28:  // ( literal string, nested, with backslash escapes
                    var depth = 1
                    i += 1
                    while i < n, depth > 0 {
                        switch base[i] {
                        case 0x5C: i += 1
                        case 0x28: depth += 1
                        case 0x29: depth -= 1
                        default: break
                        }
                        i += 1
                    }
                    push(Token(kind: .other, start: i, end: i, value: 0))
                case 0x3C:  // << or a hex string
                    if i + 1 < n, base[i + 1] == 0x3C {
                        i += 2
                    } else {
                        while i < n, base[i] != 0x3E { i += 1 }
                        i += 1
                    }
                    push(Token(kind: .other, start: i, end: i, value: 0))
                case 0x3E, 0x29, 0x5B, 0x5D, 0x7B, 0x7D:  // > ) [ ] { }
                    i += 1
                    push(Token(kind: .other, start: i, end: i, value: 0))
                case 0x2F:  // a name
                    let start = i
                    i += 1
                    while i < n, Self.isRegular(base[i]) { i += 1 }
                    push(Token(kind: .name, start: start, end: i, value: 0))
                default:
                    let start = i
                    while i < n, Self.isRegular(base[i]) { i += 1 }
                    if let value = Self.integer(base, start, i) {
                        push(Token(kind: .int, start: start, end: i, value: value))
                    } else {
                        let token = Token(kind: .keyword, start: start, end: i, value: 0)
                        if matches(token, "stream") {
                            // Stream data is skipped whole: it holds anything, comments included.
                            i =
                                Self.find(Self.endstream, in: base, from: i, count: n).map { $0 + Self.endstream.count }
                                ?? n
                        }
                        push(token)
                    }
                }
            }
        }

        private mutating func push(_ token: Token) {
            switch token.kind {
            case .int:
                if let t1, t1.kind == .keyword, matches(t1, "startxref") { startXref = token.value }
            case .name:
                if let t1, t1.kind == .name, matches(t1, "/Type") {
                    if matches(token, "/Catalog"), let object { catalogs.insert(object) }
                    if matches(token, "/XRef") { hasTrailer = true }
                    if matches(token, "/ObjStm") { hasObjectStreams = true }
                }
            case .keyword:
                if matches(token, "obj"), let t1, let t2, t1.kind == .int, t2.kind == .int {
                    object = t2.value
                } else if matches(token, "endobj") {
                    object = nil
                } else if matches(token, "R"), let t1, let t2, let t3, t1.kind == .int, t2.kind == .int,
                    t3.kind == .name, matches(t3, "/Root")
                {
                    roots.append(t2.value)
                } else if matches(token, "trailer") {
                    hasTrailer = true
                }
            case .other:
                break
            }
            t3 = t2
            t2 = t1
            t1 = token
        }

        private func matches(_ token: Token, _ word: StaticString) -> Bool {
            let length = word.utf8CodeUnitCount
            guard token.end - token.start == length else { return false }
            return memcmp(bytes + token.start, word.utf8Start, length) == 0
        }

        /// A non-negative integer of at most nine digits (object numbers and offsets), else nil.
        private static func integer(_ base: UnsafePointer<UInt8>, _ start: Int, _ end: Int) -> Int? {
            guard end > start, end - start <= 9 else { return nil }
            var value = 0
            for index in start..<end {
                let digit = Int(base[index]) - 0x30
                guard digit >= 0, digit <= 9 else { return nil }
                value = value * 10 + digit
            }
            return value
        }

        private static func find(_ pattern: [UInt8], in base: UnsafePointer<UInt8>, from start: Int, count n: Int)
            -> Int?
        {
            guard start < n else { return nil }
            return pattern.withUnsafeBytes { needle -> Int? in
                guard let found = memmem(base + start, n - start, needle.baseAddress, needle.count) else { return nil }
                return base.distance(to: found.assumingMemoryBound(to: UInt8.self))
            }
        }

        private static func isWhite(_ c: UInt8) -> Bool {
            c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00
        }

        private static func isRegular(_ c: UInt8) -> Bool {
            guard !isWhite(c) else { return false }
            switch c {
            case 0x25, 0x28, 0x29, 0x3C, 0x3E, 0x5B, 0x5D, 0x7B, 0x7D, 0x2F: return false
            default: return true
            }
        }
    }
}
