//
//  StoredList.swift
//  BrowserCore
//
//  A list as it is stored (docs/storage.md, Blobs): `{"v":<version>,"r":[<rows>]}`, read row by
//  row. A row that does not decode (damaged, or written by a build with another shape) is dropped
//  and counted, not the list; a list whose `v` is above the reader's is newer, and kept.
//

import Foundation

public struct StoredList<Row: Codable>: Codable {
    /// The list's own format version.
    public var v: Int
    public var r: [Row]
    /// History's hot list only: the oldest last visit in cold as cold was last read or written
    /// (docs/storage.md, Remove History Items), so a launch knows without decoding cold whether it
    /// holds a page past the limit. Nil in every other list, and when not known; left out then.
    public var oldest: Int?
    /// Rows left out when reading, because they did not decode.
    public private(set) var dropped = 0

    private enum CodingKeys: String, CodingKey {
        case v, r
        case oldest = "o"
    }

    public init(version: Int, rows: [Row], oldest: Int? = nil) {
        v = version
        r = rows
        self.oldest = oldest
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        v = try container.decode(Int.self, forKey: .v)
        // A hint, not data: one that does not read is unknown, and the list still reads.
        oldest = (try? container.decodeIfPresent(Int.self, forKey: .oldest)) ?? nil
        var rows = try container.nestedUnkeyedContainer(forKey: .r)
        var kept: [Row] = []
        kept.reserveCapacity(rows.count ?? 0)
        while !rows.isAtEnd {
            if let row = try? rows.decode(Row.self) {
                kept.append(row)
            } else {
                // A failed decode does not move the container on; this does.
                _ = try? rows.decode(Skipped.self)
                dropped += 1
            }
        }
        r = kept
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(v, forKey: .v)
        try container.encode(r, forKey: .r)
        try container.encodeIfPresent(oldest, forKey: .oldest)
    }

    private struct Skipped: Decodable {
        init(from decoder: any Decoder) throws {}
    }

    /// Why a stored list did not read.
    public enum Failure: Error, Equatable, Sendable {
        /// Its JSON did not read as a list.
        case damaged
        /// A newer build wrote it (`v` above `version`).
        case newer(Int)
    }

    /// The list in `json`, or why not. `version` is the newest the reader knows.
    public static func read(_ json: Data, version: Int) -> Result<StoredList, Failure> {
        guard let list = try? JSONDecoder().decode(StoredList.self, from: json) else { return .failure(.damaged) }
        guard list.v <= version else { return .failure(.newer(list.v)) }
        return .success(list)
    }

    /// `rows` as stored, keys sorted.
    public static func json(_ rows: [Row], version: Int, oldest: Int? = nil) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        return try encoder.encode(StoredList(version: version, rows: rows, oldest: oldest))
    }
}

extension StoredList: Sendable where Row: Sendable {}
