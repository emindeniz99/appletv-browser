import Foundation
import Testing

@testable import BrowserCore

/// An on-demand DASH file's segments are only in its `sidx` boxes. An offset one byte off gives
/// AVFoundation half a fragment, and the file is a stranger's, so a box that lies about its size
/// must end the reading, not the app.
@Suite struct SegmentIndexTests {
    enum Reference {
        case media(UInt32, UInt32)
        case index(UInt32)
    }

    private static func bytes(_ value: UInt64, _ count: Int) -> Data {
        Data((0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) })
    }

    static func box(_ type: String, _ content: Data) -> Data {
        bytes(UInt64(content.count + 8), 4) + Data(type.utf8) + content
    }

    static func sidx(
        version: UInt8 = 0, timescale: UInt32 = 1, firstOffset: UInt64 = 0, count: Int? = nil, _ references: [Reference]
    ) -> Data {
        var content = Data([version, 0, 0, 0]) + bytes(1, 4) + bytes(UInt64(timescale), 4)
        content += bytes(0, version == 0 ? 4 : 8) + bytes(firstOffset, version == 0 ? 4 : 8)
        content += bytes(0, 2) + bytes(UInt64(count ?? references.count), 2)
        for reference in references {
            switch reference {
            case .media(let size, let duration): content += bytes(UInt64(size), 4) + bytes(UInt64(duration), 4)
            case .index(let size): content += bytes(UInt64(size) | 0x8000_0000, 4) + bytes(0, 4)
            }
            content += bytes(0x9000_0000, 4)
        }
        return box("sidx", content)
    }

    static func part(of file: Data, _ offset: Int64, _ count: Int) -> Data {
        guard offset < Int64(file.count) else { return Data() }
        return file.subdata(in: Int(offset)..<min(file.count, Int(offset) + count))
    }

    private func read(
        _ file: Data, index: String? = nil, initialization: String? = nil, maxEntries: Int = 1000
    ) async throws -> SegmentIndex {
        try await SegmentIndex.read(
            indexRange: index.flatMap(DashByteRange.init), initialization: initialization.flatMap(DashByteRange.init),
            maxEntries: maxEntries
        ) { Self.part(of: file, $0, $1) }
    }

    private func ranges(_ index: SegmentIndex) -> [[Int64]] { index.entries.map { [$0.range.first, $0.range.last] } }

    @Test("Versions 0 and 1 count from the end of the box plus the first offset", arguments: [UInt8(0), 1])
    func versions(version: UInt8) async throws {
        let index = Self.sidx(
            version: version, timescale: 1000, firstOffset: 20, [.media(100, 4000), .media(50, 2500)])
        let end = Int64(10 + index.count)
        let found = try await read(Data(count: 10) + index, index: "10-500", initialization: "0-9")
        #expect(ranges(found) == [[end + 20, end + 119], [end + 120, end + 169]])
        #expect(found.entries.map(\.duration) == [4, 2.5])
        #expect(found.initialization == DashByteRange(first: 0, last: 9))
    }

    /// DASH-IF's `SNE_DASH_SD_CASE1A` has no `SegmentBase` at all: only the file says where its
    /// index is.
    @Test("With no ranges in the manifest the index is found after the moov box, which ends the initialization")
    func foundFromTheStart() async throws {
        let head = Self.box("ftyp", Data(count: 20)) + Self.box("moov", Data(count: 700))
        let found = try await read(head + Self.box("free", Data(count: 5)) + Self.sidx([.media(10, 1)]))
        #expect(found.initialization == DashByteRange(first: 0, last: Int64(head.count - 1)))
        #expect(found.entries.count == 1)
    }

    /// GPAC's "upfront" layout: the child boxes follow the first one, the media comes after them all.
    @Test("A hierarchical index whose child boxes all come first")
    func upfront() async throws {
        let size = Self.sidx([.media(1, 1), .media(1, 1)]).count
        let first = Self.sidx(firstOffset: UInt64(size), [.media(100, 1), .media(200, 1)])
        let second = Self.sidx(firstOffset: 300, [.media(300, 1), .media(400, 1)])
        let file = Self.sidx([.index(UInt32(size)), .index(UInt32(size))]) + first + second
        let media = Int64(file.count)
        let found = try await read(file, index: "0-10", initialization: "0-1")
        #expect(
            ranges(found) == [
                [media, media + 99], [media + 100, media + 299], [media + 300, media + 599],
                [media + 600, media + 999],
            ])
    }

    @Test("A hierarchical index whose child boxes sit before their own media")
    func interleaved() async throws {
        let child = Self.sidx([.media(100, 1)])
        let part = UInt32(child.count + 100)
        let root = Self.sidx([.index(part), .index(part)])
        let file = root + child + Data(count: 100) + child + Data(count: 100)
        let found = try await read(file, index: "0-10", initialization: "0-1")
        let first = Int64(root.count + child.count)
        #expect(ranges(found) == [[first, first + 99], [first + Int64(part), first + Int64(part) + 99]])
    }

    @Test("Boxes that lie are refused, and none makes the reader run on")
    func hostile() async throws {
        let small = "0-10"
        let cases: [(String, Data)] = [
            ("cut off", Self.sidx([.media(1, 1)]).dropLast(4)),
            ("more references than it holds", Self.sidx(count: 60_000, [.media(1, 1)])),
            ("no timescale", Self.sidx(timescale: 0, [.media(1, 1)])),
            ("an offset past Int64", Self.sidx(version: 1, firstOffset: .max, [.media(1, 1)])),
            ("an offset at Int64's end", Self.sidx(version: 1, firstOffset: UInt64(Int64.max) - 100, [.media(500, 1)])),
            ("an empty segment", Self.sidx([.media(0, 1)])),
            ("no references", Self.sidx([])),
            ("media before the index", Self.box("mdat", Data(count: 9)) + Self.sidx([.media(1, 1)])),
            ("a box smaller than its header", Data([0, 0, 0, 3]) + Data("free".utf8) + Data(count: 50)),
            ("nothing", Data()),
        ]
        for (name, file) in cases {
            await #expect(throws: DashRefusal.self, "\(name)") {
                try await read(Data(file), index: small, initialization: "0-1")
            }
        }
        await #expect(throws: DashRefusal.tooLarge) {
            try await read(
                Self.sidx(Array(repeating: .media(1, 1), count: 20)), index: small, initialization: "0-1",
                maxEntries: 10)
        }
    }

    /// Each reference of size 0 points at the same next box, which points on: 60,000 to the power of
    /// the depth, if nothing counted the boxes.
    @Test("A tree of boxes that all point at the next one is counted, not walked", .timeLimit(.minutes(1)))
    func explodingTree() async throws {
        let wide = Self.sidx(Array(repeating: .index(0), count: 5000))
        let file = (0..<5).reduce(Data()) { file, _ in file + wide } + Self.sidx([.media(1, 1)])
        await #expect(throws: DashRefusal.tooLarge) {
            try await read(file, index: "0-10", initialization: "0-1", maxEntries: .max)
        }
    }
}
